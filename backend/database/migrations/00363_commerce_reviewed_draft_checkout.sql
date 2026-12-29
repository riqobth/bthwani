-- +goose Up
-- Preserve historical snapshots. Older open drafts lack the reviewed variant
-- and unit, so they must be recreated before they can be confirmed.
ALTER TABLE commerce.draft_order_items ADD COLUMN unit text CHECK (unit IS NULL OR char_length(unit) BETWEEN 1 AND 40);
UPDATE commerce.draft_orders SET expires_at=least(expires_at, clock_timestamp()) WHERE status='open';

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.draft_order_json(d commerce.draft_orders, s merchants.stores) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', d.id,
        'storeId', d.store_id,
        'storeName', s.name,
        'reviewToken', d.review_token,
        'reviewPath', '/draft-orders/' || d.review_token::text,
        'status', CASE WHEN d.status = 'open' AND d.expires_at <= statement_timestamp() THEN 'expired' ELSE d.status END,
        'currency', d.currency,
        'subtotalMinor', d.subtotal_minor,
        'note', d.note,
        'expiresAt', d.expires_at,
        'revision', d.revision::text,
        'createdAt', d.created_at,
        'convertedOrderId', d.converted_order_id,
        'reservesStockOrFunds', false,
        'items', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'itemId', di.item_id,
                'title', di.title,
                'unit', di.unit,
                'quantity', di.quantity,
                'unitPriceMinor', di.unit_price_minor,
                'lineTotalMinor', di.line_total_minor
            ) ORDER BY di.item_id ASC)
            FROM commerce.draft_order_items di
            WHERE di.draft_order_id = d.id
        ), '[]'::jsonb)
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.draft_order_json(d commerce.draft_orders, s merchants.stores) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_store_draft_order(subject uuid, target_store bigint, item_ids bigint[], quantities integer[], p_note text DEFAULT NULL, ttl_hours integer DEFAULT 24) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    store_row merchants.stores%ROWTYPE;
    n integer;
    i integer;
    distinct_items integer;
    curr_count integer;
    v_currency text;
    v_subtotal bigint := 0;
    norm_note text := NULLIF(btrim(coalesce(p_note, '')), '');
    found_count integer;
    draft_row commerce.draft_orders%ROWTYPE;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    JOIN merchants.store_owners so ON so.store_id = target_store
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.person_id = l.person_id AND m.state = 'active'
    JOIN identity.store_access_grants g ON g.store_id = target_store AND g.person_id = l.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject
    FOR SHARE OF l, so, m, g;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF target_store IS NULL OR target_store < 1
       OR ttl_hours IS NULL OR ttl_hours NOT BETWEEN 1 AND 168
       OR item_ids IS NULL OR quantities IS NULL
       OR (norm_note IS NOT NULL AND (char_length(norm_note) > 300 OR norm_note ~ '[[:cntrl:]]')) THEN
        RETURN '400'::jsonb;
    END IF;

    n := array_length(item_ids, 1);
    IF n IS NULL OR n < 1 OR n > 25 OR array_length(quantities, 1) IS DISTINCT FROM n THEN
        RETURN '400'::jsonb;
    END IF;

    FOR i IN 1..n LOOP
        IF item_ids[i] IS NULL OR item_ids[i] < 1 OR quantities[i] IS NULL OR quantities[i] NOT BETWEEN 1 AND 99 THEN
            RETURN '400'::jsonb;
        END IF;
    END LOOP;

    SELECT count(DISTINCT x)::integer INTO distinct_items FROM unnest(item_ids) x;
    IF distinct_items <> n THEN RETURN '400'::jsonb; END IF;

    SELECT * INTO store_row FROM merchants.stores WHERE id = target_store;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT count(*)::integer, count(DISTINCT si.currency)::integer, min(si.currency), coalesce(sum(si.price_minor * req.qty), 0)::bigint
    INTO found_count, curr_count, v_currency, v_subtotal
    FROM unnest(item_ids, quantities) AS req(item_id, qty)
    JOIN catalog.store_items si ON si.id = req.item_id AND si.store_id = target_store AND si.available;

    IF found_count <> n THEN RETURN '404'::jsonb; END IF;
    IF curr_count <> 1 THEN RETURN '400'::jsonb; END IF;
    IF v_subtotal > 9007199254740991 THEN RETURN '400'::jsonb; END IF;

    -- Explicitly NO stock reservation and NO financial hold.
    INSERT INTO commerce.draft_orders(store_id, status, currency, subtotal_minor, note, expires_at, created_by)
    VALUES (target_store, 'open', v_currency, v_subtotal, norm_note, clock_timestamp() + make_interval(hours => ttl_hours), actor)
    RETURNING * INTO draft_row;

    INSERT INTO commerce.draft_order_items(draft_order_id, item_id, title, unit, quantity, unit_price_minor, line_total_minor)
    SELECT
        draft_row.id,
        si.id,
        left(p.title, 120),
        si.unit,
        req.qty,
        si.price_minor,
        si.price_minor * req.qty
    FROM unnest(item_ids, quantities) AS req(item_id, qty)
    JOIN catalog.store_items si ON si.id = req.item_id AND si.store_id = target_store
    JOIN catalog.store_skus ss ON ss.id = si.sku_id
    JOIN catalog.variants v ON v.id = ss.variant_id
    JOIN catalog.variant_details p ON p.id = v.id;

    RETURN commerce.draft_order_json(draft_row, store_row);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_store_draft_order(subject uuid, target_store bigint, item_ids bigint[], quantities integer[], p_note text, ttl_hours integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_store_draft_order(subject uuid, target_store bigint, item_ids bigint[], quantities integer[], p_note text, ttl_hours integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.bind_reviewed_draft(subject uuid, token uuid, request_key uuid, reviewed jsonb, target_order bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    person bigint;
    d commerce.draft_orders%ROWTYPE;
BEGIN
    IF token IS NULL OR reviewed->>'draftToken' IS DISTINCT FROM token::text
      OR reviewed->>'requestId' IS DISTINCT FROM request_key::text THEN RETURN -1; END IF;
    SELECT l.person_id INTO person FROM identity.identity_links l
    WHERE l.provider_subject=subject FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    SELECT * INTO d FROM commerce.draft_orders WHERE review_token=token FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF NOT EXISTS (
        SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key
          AND a.customer_person_id=person AND a.reviewed_body=reviewed
    ) THEN RETURN -1; END IF;
    IF d.status='converted' THEN
        IF d.converted_by<>person OR d.converted_request_id<>request_key OR NOT EXISTS (
            SELECT FROM commerce.orders o WHERE o.id=d.converted_order_id
              AND o.request_id=request_key AND o.customer_person_id=person
              AND (target_order IS NULL OR o.id=target_order)
        ) THEN RETURN -1; END IF;
        RETURN 1;
    END IF;
    IF d.status<>'open' OR d.expires_at<=clock_timestamp()
      OR reviewed->>'storeId' IS DISTINCT FROM d.store_id::text
      OR jsonb_typeof(reviewed->'items') IS DISTINCT FROM 'array'
      OR (target_order IS NULL AND EXISTS(SELECT FROM commerce.orders WHERE request_id=request_key))
    THEN RETURN -1; END IF;
    IF jsonb_array_length(reviewed->'items')<>(SELECT count(*) FROM commerce.draft_order_items WHERE draft_order_id=d.id)
      OR EXISTS (
        SELECT FROM commerce.draft_order_items di WHERE di.draft_order_id=d.id AND NOT EXISTS (
          SELECT FROM jsonb_array_elements(reviewed->'items') line
          WHERE line->>'itemId'=di.item_id::text AND line->>'quantity'=di.quantity::text
            AND line->'expected'->>'priceMinor'=di.unit_price_minor::text
            AND line->'expected'->>'currency'=d.currency AND line->'expected'->>'title'=di.title
            AND di.unit IS NOT NULL AND line->'expected'->>'unit'=di.unit
        )
      )
    THEN RETURN -1; END IF;
    IF target_order IS NOT NULL THEN
        IF NOT EXISTS (SELECT FROM commerce.orders o WHERE o.id=target_order AND o.request_id=request_key
          AND o.customer_person_id=person AND o.store_id=d.store_id) THEN RETURN -1; END IF;
        UPDATE commerce.draft_orders SET status='converted', converted_order_id=target_order,
          converted_by=person, converted_request_id=request_key, converted_at=clock_timestamp(),
          revision=revision+1 WHERE id=d.id;
    END IF;
    RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.bind_reviewed_draft(subject uuid, token uuid, request_key uuid, reviewed jsonb, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.bind_reviewed_draft(subject uuid, token uuid, request_key uuid, reviewed jsonb, target_order bigint) TO scope_runtime;

DROP FUNCTION commerce.confirm_draft_order(uuid, uuid, uuid, text, bigint, text, text, text);
