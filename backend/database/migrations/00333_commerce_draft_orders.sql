-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #285: Manual Draft Orders with a non-reserving review & payment link.
-- Creating, reading, or cancelling a draft order NEVER reserves stock, NEVER holds money,
-- and NEVER creates a commerce.orders row. Customer confirmation delegates directly to
-- commerce.create_order_with_coupon so all canonical stock, pricing, and eligibility rules apply.

CREATE TABLE commerce.draft_orders (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    store_id bigint NOT NULL REFERENCES merchants.stores(id),
    review_token uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'cancelled', 'converted')),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    subtotal_minor bigint NOT NULL CHECK (subtotal_minor BETWEEN 0 AND 9007199254740991),
    note text CHECK (
        note IS NULL OR (
            char_length(note) BETWEEN 1 AND 300
            AND note = btrim(note)
            AND note !~ '[[:cntrl:]]'
        )
    ),
    expires_at timestamp with time zone NOT NULL,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    created_by bigint NOT NULL REFERENCES identity.people(id),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    converted_order_id bigint REFERENCES commerce.orders(id),
    converted_by bigint REFERENCES identity.people(id),
    converted_request_id uuid,
    converted_at timestamp with time zone,
    CONSTRAINT draft_orders_converted_consistency CHECK (
        (status = 'converted') = (
            converted_order_id IS NOT NULL
            AND converted_by IS NOT NULL
            AND converted_request_id IS NOT NULL
            AND converted_at IS NOT NULL
        )
    )
);

CREATE INDEX draft_orders_store_idx ON commerce.draft_orders (store_id, id DESC);

CREATE TABLE commerce.draft_order_items (
    draft_order_id bigint NOT NULL REFERENCES commerce.draft_orders(id) ON DELETE CASCADE,
    item_id bigint NOT NULL REFERENCES catalog.store_items(id),
    title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 99),
    unit_price_minor bigint NOT NULL CHECK (unit_price_minor BETWEEN 0 AND 9007199254740991),
    line_total_minor bigint NOT NULL CHECK (line_total_minor = unit_price_minor * quantity),
    PRIMARY KEY (draft_order_id, item_id)
);

-- +goose StatementBegin
CREATE FUNCTION commerce.draft_order_json(d commerce.draft_orders, s merchants.stores) RETURNS jsonb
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
CREATE FUNCTION commerce.create_store_draft_order(subject uuid, target_store bigint, item_ids bigint[], quantities integer[], p_note text DEFAULT NULL, ttl_hours integer DEFAULT 24) RETURNS jsonb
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

    INSERT INTO commerce.draft_order_items(draft_order_id, item_id, title, quantity, unit_price_minor, line_total_minor)
    SELECT
        draft_row.id,
        si.id,
        left(p.title, 120),
        req.qty,
        si.price_minor,
        si.price_minor * req.qty
    FROM unnest(item_ids, quantities) AS req(item_id, qty)
    JOIN catalog.store_items si ON si.id = req.item_id AND si.store_id = target_store
    JOIN catalog.store_skus ss ON ss.id = si.sku_id
    JOIN catalog.variants v ON v.id = ss.variant_id
    JOIN catalog.products p ON p.id = v.product_id;

    RETURN commerce.draft_order_json(draft_row, store_row);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_store_draft_order(subject uuid, target_store bigint, item_ids bigint[], quantities integer[], p_note text, ttl_hours integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_store_draft_order(subject uuid, target_store bigint, item_ids bigint[], quantities integer[], p_note text, ttl_hours integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.list_store_draft_orders(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    store_row merchants.stores%ROWTYPE;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    JOIN merchants.store_owners so ON so.store_id = target_store
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.person_id = l.person_id AND m.state = 'active'
    JOIN identity.store_access_grants g ON g.store_id = target_store AND g.person_id = l.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject
    FOR SHARE OF l, so, m, g;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    SELECT * INTO store_row FROM merchants.stores WHERE id = target_store;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    RETURN coalesce((
        SELECT jsonb_agg(commerce.draft_order_json(d, store_row) ORDER BY d.id DESC)
        FROM (
            SELECT * FROM commerce.draft_orders
            WHERE store_id = target_store
            ORDER BY id DESC
            LIMIT 30
        ) d
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.list_store_draft_orders(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.list_store_draft_orders(subject uuid, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.cancel_store_draft_order(subject uuid, target_store bigint, draft_id bigint, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    store_row merchants.stores%ROWTYPE;
    d commerce.draft_orders%ROWTYPE;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    JOIN merchants.store_owners so ON so.store_id = target_store
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.person_id = l.person_id AND m.state = 'active'
    JOIN identity.store_access_grants g ON g.store_id = target_store AND g.person_id = l.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject
    FOR SHARE OF l, so, m, g;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF draft_id IS NULL OR draft_id < 1 OR expected_revision IS NULL OR expected_revision < 1 THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO store_row FROM merchants.stores WHERE id = target_store;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO d FROM commerce.draft_orders WHERE id = draft_id AND store_id = target_store FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF d.status = 'cancelled' AND d.revision - 1 = expected_revision THEN
        RETURN commerce.draft_order_json(d, store_row);
    END IF;
    IF d.revision <> expected_revision OR d.status <> 'open' OR d.expires_at <= clock_timestamp() THEN
        RETURN '409'::jsonb;
    END IF;

    UPDATE commerce.draft_orders
    SET status = 'cancelled', revision = d.revision + 1
    WHERE id = d.id
    RETURNING * INTO d;

    RETURN commerce.draft_order_json(d, store_row);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.cancel_store_draft_order(subject uuid, target_store bigint, draft_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.cancel_store_draft_order(subject uuid, target_store bigint, draft_id bigint, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.get_draft_order_by_token(p_token uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    d commerce.draft_orders%ROWTYPE;
    s merchants.stores%ROWTYPE;
    items_available boolean;
BEGIN
    IF p_token IS NULL OR p_token = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO d FROM commerce.draft_orders WHERE review_token = p_token;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    SELECT * INTO s FROM merchants.stores WHERE id = d.store_id;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    -- Boolean availability only: never expose stock counts or customer PII.
    SELECT NOT EXISTS (
        SELECT 1 FROM commerce.draft_order_items di
        LEFT JOIN catalog.store_items si ON si.id = di.item_id AND si.store_id = d.store_id AND si.available
        WHERE di.draft_order_id = d.id AND si.id IS NULL
    ) INTO items_available;

    RETURN commerce.draft_order_json(d, s) || jsonb_build_object('itemsAvailable', items_available);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.get_draft_order_by_token(p_token uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.get_draft_order_by_token(p_token uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.confirm_draft_order(subject uuid, p_token uuid, p_request_key uuid, p_handover_method text DEFAULT 'pickup', p_service_area_id bigint DEFAULT NULL, p_delivery_address text DEFAULT NULL, p_recipient_name text DEFAULT NULL, p_delivery_source text DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    d commerce.draft_orders%ROWTYPE;
    v_item_ids bigint[];
    v_quantities integer[];
    v_order_id bigint;
BEGIN
    IF p_token IS NULL OR p_token = '00000000-0000-0000-0000-000000000000'::uuid
       OR p_request_key IS NULL OR p_request_key = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT l.person_id INTO actor FROM identity.identity_links l WHERE l.provider_subject = subject FOR SHARE OF l;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    SELECT * INTO d FROM commerce.draft_orders WHERE review_token = p_token FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF d.status = 'converted' AND d.converted_by = actor AND d.converted_request_id = p_request_key THEN
        RETURN jsonb_build_object(
            'draftOrderId', d.id,
            'orderId', d.converted_order_id,
            'status', 'converted'
        );
    END IF;
    IF d.status <> 'open' OR d.expires_at <= clock_timestamp() THEN
        RETURN '409'::jsonb;
    END IF;

    SELECT array_agg(di.item_id ORDER BY di.item_id), array_agg(di.quantity ORDER BY di.item_id)
    INTO v_item_ids, v_quantities
    FROM commerce.draft_order_items di
    WHERE di.draft_order_id = d.id;

    -- The canonical checkout locks and prices the current items. Roll back its
    -- writes if that snapshot differs from the prices the customer reviewed.
    BEGIN
        v_order_id := commerce.create_order_with_coupon(
            subject, d.store_id, p_request_key, v_item_ids, v_quantities,
            p_handover_method, p_service_area_id, p_delivery_address, p_recipient_name,
            p_delivery_source, NULL, NULL, NULL
        );
        IF v_order_id > 0 AND (
            NOT EXISTS (SELECT FROM commerce.orders o WHERE o.id = v_order_id AND o.currency = d.currency)
            OR EXISTS (
                SELECT FROM commerce.draft_order_items di
                WHERE di.draft_order_id = d.id AND NOT EXISTS (
                    SELECT FROM commerce.order_items oi
                    WHERE oi.order_id = v_order_id AND oi.item_id = di.item_id
                      AND oi.quantity = di.quantity AND oi.unit_price_minor = di.unit_price_minor
                )
            )
            OR (SELECT count(*) FROM commerce.order_items WHERE order_id = v_order_id)
               <> (SELECT count(*) FROM commerce.draft_order_items WHERE draft_order_id = d.id)
        ) THEN
            RAISE EXCEPTION USING ERRCODE = 'BTH01', MESSAGE = 'Draft prices changed';
        END IF;
    EXCEPTION WHEN SQLSTATE 'BTH01' THEN
        RETURN '409'::jsonb;
    END;
    IF v_order_id = 0 THEN RETURN '403'::jsonb; END IF;
    IF v_order_id IS NULL OR v_order_id < 0 THEN RETURN '409'::jsonb; END IF;

    UPDATE commerce.draft_orders
    SET status = 'converted',
        converted_order_id = v_order_id,
        converted_by = actor,
        converted_request_id = p_request_key,
        converted_at = clock_timestamp(),
        revision = d.revision + 1
    WHERE id = d.id;

    RETURN jsonb_build_object(
        'draftOrderId', d.id,
        'orderId', v_order_id,
        'status', 'converted'
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.confirm_draft_order(subject uuid, p_token uuid, p_request_key uuid, p_handover_method text, p_service_area_id bigint, p_delivery_address text, p_recipient_name text, p_delivery_source text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.confirm_draft_order(subject uuid, p_token uuid, p_request_key uuid, p_handover_method text, p_service_area_id bigint, p_delivery_address text, p_recipient_name text, p_delivery_source text) TO scope_runtime;
