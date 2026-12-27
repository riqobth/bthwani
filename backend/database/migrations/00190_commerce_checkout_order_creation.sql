-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text DEFAULT NULL::text, req_service_area_id bigint DEFAULT NULL::bigint, req_delivery_address text DEFAULT NULL::text, req_recipient_name text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT commerce.create_order_on_stock(subject,target_store,request_key,item_ids,quantities,
        req_handover_method,req_service_area_id,req_delivery_address,req_recipient_name,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text, req_service_area_id bigint, req_delivery_address text, req_recipient_name text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_on_stock(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text, req_service_area_id bigint, req_delivery_address text, req_recipient_name text, req_stock_branch uuid) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT commerce.create_order_on_stock_typed(subject,target_store,request_key,item_ids,quantities,
   req_handover_method,req_service_area_id,req_delivery_address,req_recipient_name,req_stock_branch,
   NULL,NULL,NULL,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_on_stock(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text, req_service_area_id bigint, req_delivery_address text, req_recipient_name text, req_stock_branch uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_on_stock_typed(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text, req_service_area_id bigint, req_delivery_address text, req_recipient_name text, req_stock_branch uuid, req_kind text, expected_revision bigint, expected_rate bigint, expected_currency text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    person bigint;
    existing_order RECORD;
    store_accepting boolean;
    pickup_ok boolean;
    delivery_ok boolean;
    schedule_is_enabled boolean;
    snap_city_name text;
    snap_area_name text;
    matched_count integer;
    currency_count integer;
    order_currency text;
    computed_total numeric;
    final_total bigint;
    result bigint;
BEGIN
    IF item_ids IS NULL OR quantities IS NULL OR
       cardinality(item_ids) < 1 OR cardinality(item_ids) > 50 OR
       cardinality(item_ids) <> cardinality(quantities) THEN
        RETURN -2;
    END IF;

    IF req_kind IS NOT NULL AND (
       req_kind NOT IN ('mass','volume','length') OR cardinality(item_ids)<>1
       OR array_ndims(item_ids)<>1 OR array_lower(item_ids,1)<>1
       OR array_ndims(quantities)<>1 OR array_lower(quantities,1)<>1
       OR expected_revision IS NULL OR expected_revision<1
       OR expected_rate IS NULL OR expected_rate NOT BETWEEN 0 AND 9007199254740991
       OR expected_currency IS NULL OR expected_currency !~ '^[A-Z]{3}$'
       OR req_handover_method IS DISTINCT FROM 'pickup'
    ) THEN RETURN -2; END IF;

    IF EXISTS (
        SELECT 1 FROM unnest(item_ids, quantities) AS r(item_id, qty)
        WHERE r.item_id IS NULL OR r.item_id < 1 OR r.item_id > 9007199254740991 OR
              r.qty IS NULL OR r.qty < 1 OR r.qty > CASE WHEN req_kind IS NULL THEN 10000 ELSE 2147483647 END
    ) THEN
        RETURN -2;
    END IF;

    IF (SELECT count(DISTINCT x) FROM unnest(item_ids) AS x) <> cardinality(item_ids) THEN
        RETURN -2;
    END IF;

    IF req_handover_method IS NOT NULL AND req_handover_method NOT IN ('pickup', 'delivery') THEN
        RETURN -2;
    END IF;

    IF req_handover_method = 'delivery' THEN
        IF req_service_area_id IS NULL OR req_service_area_id < 1 OR req_service_area_id > 9007199254740991 OR
           req_delivery_address IS NULL OR char_length(req_delivery_address) NOT BETWEEN 1 AND 240 OR
           btrim(req_delivery_address) <> req_delivery_address OR req_delivery_address ~ '[[:cntrl:]]' OR
           req_recipient_name IS NULL OR char_length(req_recipient_name) NOT BETWEEN 1 AND 100 OR
           btrim(req_recipient_name) <> req_recipient_name OR req_recipient_name ~ '[[:cntrl:]]' THEN
            RETURN -2;
        END IF;
    ELSIF req_service_area_id IS NOT NULL OR req_delivery_address IS NOT NULL OR req_recipient_name IS NOT NULL THEN
        RETURN -2;
    END IF;

    SELECT l.person_id INTO person
    FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    -- A saved measured review cannot be spent by a legacy count-based
    -- command, even when called directly without the HTTP checkout guard.
    IF req_kind IS NULL AND EXISTS(
      SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND
        (a.customer_person_id<>person
         OR (a.closed AND NOT EXISTS(SELECT FROM commerce.orders o WHERE o.request_id=request_key))
         OR EXISTS(SELECT FROM jsonb_array_elements(CASE WHEN jsonb_typeof(a.reviewed_body->'items')='array'
           THEN a.reviewed_body->'items' ELSE '[]'::jsonb END) line WHERE line ? 'measuredQuantity'))
    ) THEN RETURN -1; END IF;

    SELECT o.id, o.customer_person_id, o.store_id, o.handover_method,
           o.delivery_service_area_id, o.delivery_address, o.recipient_name
    INTO existing_order
    FROM commerce.orders o
    WHERE o.request_id = request_key
    FOR SHARE;
    IF FOUND THEN
        -- A legacy request cannot replay a measured priced lot as one unit.
        IF req_kind IS NULL AND EXISTS (
          SELECT FROM commerce.order_measured_quantities WHERE order_id=existing_order.id
        ) THEN RETURN -1; END IF;
        IF req_kind IS NOT NULL THEN
          IF existing_order.customer_person_id=person AND existing_order.store_id=target_store
             AND existing_order.handover_method IS NOT DISTINCT FROM req_handover_method
             AND existing_order.delivery_service_area_id IS NOT DISTINCT FROM req_service_area_id
             AND existing_order.delivery_address IS NOT DISTINCT FROM req_delivery_address
             AND existing_order.recipient_name IS NOT DISTINCT FROM req_recipient_name
             AND EXISTS (SELECT FROM commerce.order_measured_quantities m
               WHERE m.order_id=existing_order.id AND m.item_id=item_ids[1]
               AND m.kind=req_kind AND m.requested_base=quantities[1]
               AND m.offer_revision=expected_revision AND m.rate_minor=expected_rate
               AND m.currency=expected_currency)
          THEN RETURN existing_order.id; END IF;
          RETURN -1;
        END IF;
        IF existing_order.customer_person_id = person AND existing_order.store_id = target_store AND
           existing_order.handover_method IS NOT DISTINCT FROM req_handover_method AND
           existing_order.delivery_service_area_id IS NOT DISTINCT FROM req_service_area_id AND
           existing_order.delivery_address IS NOT DISTINCT FROM req_delivery_address AND
           existing_order.recipient_name IS NOT DISTINCT FROM req_recipient_name AND
           NOT EXISTS (
               SELECT 1 FROM (
                   SELECT item_id, quantity FROM commerce.order_items WHERE order_id = existing_order.id
               ) AS a
               FULL OUTER JOIN (
                   SELECT r.item_id, r.qty AS quantity FROM unnest(item_ids, quantities) AS r(item_id, qty)
               ) AS b
               ON a.item_id = b.item_id AND a.quantity = b.quantity
               WHERE a.item_id IS NULL OR b.item_id IS NULL
           )
        THEN
            RETURN existing_order.id;
        END IF;
        RETURN -1;
    END IF;

    SELECT a.accepting_orders, a.pickup_enabled, a.delivery_enabled, a.schedule_enabled
    INTO store_accepting, pickup_ok, delivery_ok, schedule_is_enabled
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN merchants.store_availability a ON a.store_id = d.store_id
    WHERE d.store_id = target_store AND d.stage = 'published'
    FOR SHARE OF d, a, m;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF NOT store_accepting THEN RETURN -6; END IF;
    IF schedule_is_enabled AND NOT merchants.store_schedule_open(target_store, now()) THEN RETURN -6; END IF;
    -- Legacy callers may omit the method only where pickup is available.
    -- An order without a reviewed destination cannot enter dispatch.
    IF NOT pickup_ok AND req_handover_method IS DISTINCT FROM 'delivery' THEN RETURN -6; END IF;
    IF req_handover_method = 'delivery' THEN
        IF NOT delivery_ok THEN RETURN -6; END IF;
        SELECT c.name, sa.name INTO snap_city_name, snap_area_name
        FROM merchants.store_service_areas ssa
        JOIN geography.service_areas sa ON sa.id = ssa.service_area_id AND sa.active
        JOIN geography.cities c ON c.id = sa.city_id AND c.active
        WHERE ssa.store_id = target_store AND ssa.service_area_id = req_service_area_id
        FOR SHARE OF ssa, sa, c;
        IF NOT FOUND THEN RETURN -6; END IF;
    END IF;

    -- Lock distinct stock identities in stable order, before locking offers.
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT i.stock_id FROM catalog.store_items i
                   WHERE i.store_id=target_store AND i.id=ANY(item_ids))
    ORDER BY s.id FOR UPDATE OF s;
    IF req_stock_branch IS NOT NULL THEN
        PERFORM s.id FROM inventory.stock s
        WHERE s.branch_store_id=target_store AND s.branch_id=req_stock_branch AND s.parent_stock_id IN
          (SELECT i.stock_id FROM catalog.store_items i WHERE i.store_id=target_store AND i.id=ANY(item_ids))
        ORDER BY s.id FOR UPDATE OF s;
    END IF;
    PERFORM i.id
    FROM catalog.store_items i
    JOIN unnest(item_ids) AS r(item_id) ON r.item_id = i.id
    WHERE i.store_id = target_store
    ORDER BY i.id
    FOR UPDATE OF i;

    -- Legacy requests may never interpret measured base units as item counts.
    IF req_kind IS NULL AND EXISTS (
      SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units m ON m.stock_id=i.stock_id
      WHERE i.store_id=target_store AND i.id=ANY(item_ids)
    ) THEN RETURN -3; END IF;
    IF req_kind IS NOT NULL AND NOT EXISTS (
      SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units m ON m.stock_id=i.stock_id
      WHERE i.store_id=target_store AND i.id=item_ids[1] AND m.kind=req_kind
        AND m.basis_base=1000 AND EXISTS (SELECT FROM catalog.variable_offer_terms t WHERE t.item_id=i.id AND t.revision=expected_revision)
        AND i.price_minor=expected_rate AND i.currency=expected_currency
        AND i.unit=inventory.measured_base_unit(req_kind)
        AND catalog.measured_price_minor(i.price_minor,quantities[1]) IS NOT NULL
    ) THEN RETURN -1; END IF;

    SELECT count(*)::integer,
           count(DISTINCT i.currency)::integer,
           MIN(i.currency),
           CASE WHEN req_kind IS NULL THEN COALESCE(SUM(i.price_minor::numeric * r.qty::numeric), 0)
                ELSE catalog.measured_price_minor(min(i.price_minor),min(r.qty)::bigint)::numeric END
    INTO matched_count, currency_count, order_currency, computed_total
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    WHERE i.available = true;

    IF matched_count <> cardinality(item_ids) OR currency_count <> 1 OR
       computed_total IS NULL OR computed_total < 0 OR computed_total > 9007199254740991 THEN
        RETURN -3;
    END IF;
    IF EXISTS (
        SELECT 1 FROM (
            SELECT CASE WHEN req_stock_branch IS NULL THEN i.stock_id ELSE located.id END AS resolved, SUM(r.qty) AS demanded
            FROM unnest(item_ids,quantities) AS r(item_id,qty)
            JOIN catalog.store_items i ON i.id=r.item_id AND i.store_id=target_store
            LEFT JOIN inventory.stock located ON located.parent_stock_id=i.stock_id
                AND located.branch_store_id=target_store AND located.branch_id=req_stock_branch
            GROUP BY 1
        ) d LEFT JOIN inventory.stock s ON s.id=d.resolved
        WHERE s.id IS NULL OR d.demanded>inventory.saleable_lot_qty(s.id,s.available_qty)
    ) THEN RETURN -3; END IF;
    -- A zero total cannot fund a delivery hold. Its only method must
    -- be available at checkout, under the same Store lock as ordering.
    IF computed_total = 0 AND (NOT pickup_ok OR req_handover_method = 'delivery') THEN RETURN -6; END IF;
    final_total := computed_total::bigint;

    LOOP
        INSERT INTO commerce.orders (
            id, request_id, customer_person_id, store_id, status, currency, total_minor,
            handover_method, delivery_service_area_id, delivery_city_name,
            delivery_service_area_name, delivery_address, recipient_name
        )
        VALUES (
            nextval('commerce.order_ids'), request_key, person, target_store, 'pending', order_currency, final_total,
            req_handover_method, req_service_area_id, snap_city_name,
            snap_area_name, req_delivery_address, req_recipient_name
        )
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;

    INSERT INTO commerce.order_items (order_id, item_id, catalog_stock_id, stock_id, title, unit, unit_price_minor, quantity, line_total_minor)
    SELECT result, i.id, i.stock_id, CASE WHEN req_stock_branch IS NULL THEN i.stock_id ELSE located.id END, p.title,
           CASE WHEN req_kind IS NULL THEN i.unit ELSE r.qty::text||' '||inventory.measured_base_unit(req_kind) END,
           CASE WHEN req_kind IS NULL THEN i.price_minor ELSE final_total END,
           CASE WHEN req_kind IS NULL THEN r.qty ELSE 1 END,
           CASE WHEN req_kind IS NULL THEN (i.price_minor::numeric * r.qty::numeric)::bigint ELSE final_total END
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    LEFT JOIN inventory.stock located ON located.parent_stock_id=i.stock_id
        AND located.branch_store_id=target_store AND located.branch_id=req_stock_branch
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    ORDER BY i.id;

    IF req_kind IS NOT NULL THEN
      INSERT INTO commerce.order_measured_quantities
        (order_id,item_id,kind,requested_base,basis_base,rate_minor,currency,offer_revision,amount_minor)
      VALUES(result,item_ids[1],req_kind,quantities[1],1000,expected_rate,expected_currency,expected_revision,final_total);
    END IF;

    PERFORM inventory.reserve(result,d.stock_id,d.unit,d.quantity)
    FROM (SELECT oi.stock_id,s.unit,
            sum(CASE WHEN req_kind IS NULL THEN oi.quantity ELSE quantities[1] END)::integer AS quantity
          FROM commerce.order_items oi JOIN inventory.stock s ON s.id=oi.stock_id
          WHERE oi.order_id=result GROUP BY oi.stock_id,s.unit) d
    ORDER BY d.stock_id;
    PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
    FROM (SELECT DISTINCT catalog_stock_id AS stock_id FROM commerce.order_items WHERE order_id=result) d
    ORDER BY d.stock_id;
    PERFORM finance.capture_preview_order_terms(result);
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT001' THEN
    RETURN -3;
WHEN unique_violation THEN
    RETURN -1;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_on_stock_typed(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text, req_service_area_id bigint, req_delivery_address text, req_recipient_name text, req_stock_branch uuid, req_kind text, expected_revision bigint, expected_rate bigint, expected_currency text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_coupon(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    norm_code text;
    existing_order bigint;
    existing_code text;
    result bigint;
BEGIN
    IF coupon_code IS NOT NULL THEN
        norm_code := upper(btrim(coupon_code));
        IF char_length(norm_code) NOT BETWEEN 3 AND 32 OR norm_code !~ '^[A-Z0-9_-]+$' THEN
            RETURN -2;
        END IF;
    END IF;
    PERFORM 1 FROM identity.identity_links l JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN
        RETURN -4;
    END IF;
    existing_order := commerce.customer_order_request(subject, request_key);
    IF existing_order > 0 THEN
        SELECT r.code INTO existing_code FROM promotions.order_redemptions r WHERE r.order_id = existing_order;
        IF existing_code IS DISTINCT FROM norm_code THEN
            RETURN -1;
        END IF;
    END IF;
    result := commerce.create_order_with_pickup(
        subject, target_store, request_key, item_ids, quantities,
        handover_method, service_area_id, delivery_address, recipient_name,
        requested_source, pickup_branch, pickup_revision
    );
    IF result > 0 AND existing_order <= 0 AND norm_code IS NOT NULL THEN
        PERFORM promotions.redeem_order_coupon(target_store, norm_code, result);
    END IF;
    RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_coupon(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text) FROM PUBLIC;
