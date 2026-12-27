-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE existing bigint; result bigint; pickup jsonb; person bigint; mode text;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR item IS NULL OR item NOT BETWEEN 1 AND 9007199254740991
  OR target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
  OR kind IS NULL OR kind NOT IN ('mass','volume','length')
  OR requested_base IS NULL OR requested_base<1 OR expected_revision IS NULL OR expected_revision<1
  OR expected_rate IS NULL OR expected_rate NOT BETWEEN 0 AND 9007199254740991
  OR expected_currency IS NULL OR expected_currency !~ '^[A-Z]{3}$'
  OR catalog.measured_price_minor(expected_rate,requested_base) IS NULL
  OR (pickup_branch IS NULL)<>(pickup_revision IS NULL)
  OR (pickup_branch IS NOT NULL AND pickup_revision<1)
  OR (pickup_branch IS NULL)=(central_pickup IS NULL)
  OR (central_pickup IS NOT NULL AND (
    jsonb_typeof(central_pickup) IS DISTINCT FROM 'object'
    OR jsonb_typeof(central_pickup->'name') IS DISTINCT FROM 'string'
    OR jsonb_typeof(central_pickup->'city') IS DISTINCT FROM 'string'
    OR jsonb_typeof(central_pickup->'address') IS DISTINCT FROM 'string'
    OR char_length(central_pickup->>'name') NOT BETWEEN 1 AND 100
    OR char_length(central_pickup->>'city') NOT BETWEEN 1 AND 80
    OR char_length(central_pickup->>'address') NOT BETWEEN 1 AND 240
    OR central_pickup IS DISTINCT FROM jsonb_build_object('name',central_pickup->>'name',
       'city',central_pickup->>'city','address',central_pickup->>'address')
  ))
 THEN RETURN -2; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 -- Recheck the canonical durable intent under the same Person lock even for
 -- direct database callers. The generic guard remains the HTTP transaction's
 -- first fence. A saved request cannot be repurposed for a different measure.
 IF EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND
   (a.customer_person_id<>person OR a.reviewed_body->>'storeId' IS DISTINCT FROM target_store::text
    OR a.reviewed_body->>'requestId' IS DISTINCT FROM request_key::text
    OR a.reviewed_body->>'handoverMethod' IS DISTINCT FROM 'pickup'
    OR coalesce(a.reviewed_body->>'paymentMode','wallet')<>'wallet'
    OR a.reviewed_body ? 'couponCode' OR a.reviewed_body ? 'deliveryDestination'
    OR a.reviewed_body ? 'deliverySource' OR a.reviewed_body ? 'savedAddressId'
    OR jsonb_typeof(a.reviewed_body->'items') IS DISTINCT FROM 'array'
    OR CASE WHEN jsonb_typeof(a.reviewed_body->'items')='array' THEN jsonb_array_length(a.reviewed_body->'items') ELSE -1 END<>1
    OR a.reviewed_body#>>'{items,0,itemId}' IS DISTINCT FROM item::text
    OR a.reviewed_body#>>'{items,0,quantity}' IS DISTINCT FROM '1'
    OR a.reviewed_body#>>'{items,0,expected,unit}' IS DISTINCT FROM
       (requested_base::text||' '||inventory.measured_base_unit(kind))
    OR a.reviewed_body#>>'{items,0,expected,priceMinor}' IS DISTINCT FROM
       catalog.measured_price_minor(expected_rate,requested_base)::text
    OR a.reviewed_body#>>'{items,0,expected,currency}' IS DISTINCT FROM expected_currency
    OR a.reviewed_body#>'{items,0,measuredQuantity}' IS DISTINCT FROM
       jsonb_build_object('kind',kind,'baseUnit',inventory.measured_base_unit(kind),
         'requestedBase',requested_base,'basisBase',1000,'rateMinor',expected_rate,
         'currency',expected_currency,'offerRevision',expected_revision::text,
         'amountMinor',catalog.measured_price_minor(expected_rate,requested_base))
    OR a.reviewed_body#>>'{pickupSelection,branchId}' IS DISTINCT FROM pickup_branch::text
    OR a.reviewed_body#>>'{pickupSelection,revision}' IS DISTINCT FROM pickup_revision::text
    OR a.reviewed_body->'centralPickup' IS DISTINCT FROM central_pickup))
 THEN RETURN -1; END IF;
 IF NOT EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key)
  AND EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.customer_person_id=person AND NOT a.closed
    AND (a.reviewed_body->>'storeId'=target_store::text OR a.reviewed_body->>'storeId' IS NULL))
 THEN RETURN -1; END IF;
 existing:=commerce.customer_order_request(subject,request_key);
 -- Go uses guard_checkout_attempt in the same transaction. A closed attempt
 -- must also remain fenced at this owner if a delayed command arrives.
 IF existing=0 AND EXISTS(SELECT FROM commerce.checkout_attempts
   WHERE request_id=request_key AND closed) THEN RETURN -1; END IF;
 IF existing>0 THEN
  SELECT location INTO pickup FROM commerce.order_pickup_locations WHERE order_id=existing;
  IF (pickup->>'branchId') IS DISTINCT FROM pickup_branch::text
   OR (pickup->>'revision') IS DISTINCT FROM pickup_revision::text
   OR (central_pickup IS NOT NULL AND pickup IS DISTINCT FROM central_pickup)
  THEN RETURN -1; END IF;
 ELSIF pickup_branch IS NOT NULL THEN
  PERFORM 1 FROM merchants.store_branches b
  JOIN geography.service_areas sa ON sa.id=b.service_area_id AND sa.active
  JOIN geography.cities c ON c.id=sa.city_id AND c.active
  WHERE b.store_id=target_store AND b.id=pickup_branch AND b.enabled AND b.pickup_public
    AND b.revision=pickup_revision FOR SHARE OF b,sa,c;
  IF NOT FOUND THEN RETURN -1; END IF;
  SELECT location INTO pickup FROM merchants.available_pickup_branches
   WHERE store_id=target_store AND id=pickup_branch;
  IF NOT FOUND THEN RETURN -1; END IF;
 ELSE
  -- Pin the published central destination while the shared order owner
  -- validates availability and reserves stock. Replays use the stored snapshot.
  SELECT jsonb_build_object('name',s.name,'city',d.city,'address',d.address)
   INTO pickup FROM merchants.stores s
   JOIN merchants.store_drafts d ON d.store_id=s.id AND d.stage='published'
   WHERE s.id=target_store FOR SHARE OF s,d;
  IF NOT FOUND OR pickup IS DISTINCT FROM central_pickup THEN RETURN -1; END IF;
 END IF;
 result:=commerce.create_order_on_stock_typed(subject,target_store,request_key,ARRAY[item],
  ARRAY[requested_base],'pickup',NULL,NULL,NULL,pickup_branch,kind,expected_revision,expected_rate,expected_currency);
 IF result<=0 THEN RETURN result; END IF;
 -- Compare the reviewed title with the immutable line, including replay.
 -- Raising here rolls back any newly created order and inventory effects.
 IF EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND
   a.reviewed_body#>>'{items,0,expected,title}' IS DISTINCT FROM
   (SELECT oi.title FROM commerce.order_items oi WHERE oi.order_id=result AND oi.item_id=item))
 THEN RAISE EXCEPTION 'Measured review title changed' USING ERRCODE='BM002'; END IF;
 SELECT coalesce(v.payment_mode,'wallet') INTO mode FROM finance.order_commission_terms t
 LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id WHERE t.order_id=result;
 IF mode IS DISTINCT FROM 'wallet' OR EXISTS(SELECT FROM finance.order_tenders WHERE order_id=result)
  OR EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=result)
 THEN RAISE EXCEPTION 'Unsupported measured payment terms' USING ERRCODE='BM001'; END IF;
 IF existing=0 AND pickup IS NOT NULL THEN
  INSERT INTO commerce.order_pickup_locations(order_id,location) VALUES(result,pickup);
 END IF;
 RETURN result;
EXCEPTION WHEN SQLSTATE 'BM001' THEN RETURN -3;
 WHEN SQLSTATE 'BM002' THEN RETURN -1;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) TO scope_runtime;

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

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_delivery_source(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    existing_order bigint;
    order_id bigint;
    existing_source text;
    store_pool_ok boolean;
    platform_pool_ok boolean;
BEGIN
    IF requested_source IS NOT NULL AND requested_source NOT IN ('bthwani', 'store') THEN RETURN -2; END IF;
    IF handover_method = 'delivery' AND requested_source IS NULL THEN RETURN -2; END IF;
    IF handover_method IS DISTINCT FROM 'delivery' AND requested_source IS NOT NULL THEN RETURN -2; END IF;

    PERFORM 1 FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    existing_order := commerce.customer_order_request(subject, request_key);
    IF existing_order <= 0 AND handover_method = 'delivery' THEN
        SELECT a.store_delivery_enabled, a.platform_delivery_enabled
        INTO store_pool_ok, platform_pool_ok
        FROM merchants.store_availability a
        WHERE a.store_id = target_store;
        IF FOUND AND ((requested_source = 'store' AND NOT store_pool_ok)
                   OR (requested_source = 'bthwani' AND NOT platform_pool_ok)) THEN
            RETURN -1;
        END IF;
    END IF;

    order_id := commerce.create_order(subject, target_store, request_key, item_ids, quantities,
        handover_method, service_area_id, delivery_address, recipient_name);
    IF order_id <= 0 OR requested_source IS NULL THEN RETURN order_id; END IF;

    IF existing_order > 0 THEN
        SELECT o.delivery_source INTO existing_source FROM commerce.orders o WHERE o.id = order_id;
        IF existing_source IS DISTINCT FROM requested_source THEN RETURN -1; END IF;
    ELSE
        UPDATE commerce.orders o SET delivery_source = requested_source
        WHERE o.id = order_id AND o.handover_method = 'delivery';
        IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
    RETURN order_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_delivery_source(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_mixed_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint, wallet_minor bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; existing bigint; result bigint; ord commerce.orders%ROWTYPE;
  split finance.order_tender_splits%ROWTYPE; mode text; qualification jsonb; required boolean;
  old_address bigint;
BEGIN
  IF handover_method IS DISTINCT FROM 'delivery' OR requested_source IS DISTINCT FROM 'bthwani'
    OR pickup_branch IS NOT NULL OR pickup_revision IS NOT NULL OR wallet_minor IS NULL
    OR wallet_minor NOT BETWEEN 1 AND 9007199254740991
    OR (lat IS NULL)<>(lon IS NULL) OR (lat IS NOT NULL AND NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))
    OR (saved_address IS NOT NULL AND saved_address NOT BETWEEN 1 AND 9007199254740991)
  THEN RETURN -2; END IF;
  SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
  IF NOT FOUND THEN RETURN -4; END IF;
  existing:=commerce.customer_order_request(subject,request_key);
  IF existing>0 THEN
    SELECT * INTO split FROM finance.order_tender_splits WHERE order_id=existing;
    IF NOT FOUND OR split.wallet_minor<>wallet_minor OR coalesce(risk_confirmed,false) IS DISTINCT FROM
      EXISTS (SELECT FROM commerce.cash_order_confirmations WHERE order_id=existing)
    THEN RETURN -1; END IF;
    SELECT * INTO ord FROM commerce.orders WHERE id=existing;
    SELECT address_id INTO old_address FROM commerce.order_saved_addresses WHERE order_id=existing;
    IF ord.delivery_latitude IS DISTINCT FROM lat OR ord.delivery_longitude IS DISTINCT FROM lon
      OR old_address IS DISTINCT FROM saved_address THEN RETURN -1; END IF;
  ELSE
    qualification:=commerce.customer_order_qualification(subject);
    IF qualification IS NULL THEN RETURN -4; END IF;
    required:=(qualification->>'verifiedSuccessfulOrderCount')::integer<3;
    IF required AND risk_confirmed IS NOT TRUE THEN RETURN -5; END IF;
    IF saved_address IS NOT NULL THEN
      PERFORM 1 FROM geography.customer_addresses a WHERE a.id=saved_address AND a.person_id=person
        AND a.service_area_id=create_order_with_mixed_tender.service_area_id AND a.address=delivery_address AND a.recipient_name=create_order_with_mixed_tender.recipient_name
        AND a.latitude IS NOT DISTINCT FROM lat AND a.longitude IS NOT DISTINCT FROM lon FOR SHARE;
      IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
  END IF;
  result:=commerce.create_order_with_coupon(subject,target_store,request_key,item_ids,quantities,handover_method,
    service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision,coupon_code);
  IF result<=0 THEN RETURN result; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=result;
  SELECT v.payment_mode INTO mode FROM finance.order_commission_terms t
    JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
    WHERE t.order_id=result AND v.scope='synthetic_preview' AND v.currency=ord.currency;
  IF mode IS DISTINCT FROM 'mixed' OR ord.total_minor<=wallet_minor
    OR ord.handover_method IS DISTINCT FROM 'delivery' OR ord.delivery_source IS DISTINCT FROM 'bthwani'
  THEN RAISE EXCEPTION 'Invalid mixed tender' USING ERRCODE='BT003'; END IF;
  IF existing>0 THEN
    IF split.cash_minor<>ord.total_minor-wallet_minor OR split.currency<>ord.currency THEN
      RAISE EXCEPTION 'Conflicting mixed tender' USING ERRCODE='BT003'; END IF;
  ELSE
    INSERT INTO finance.order_tenders(order_id,mode) VALUES(result,'mixed');
    INSERT INTO finance.order_tender_splits VALUES(result,wallet_minor,ord.total_minor-wallet_minor,ord.currency);
    IF risk_confirmed IS TRUE THEN
      INSERT INTO commerce.cash_order_confirmations(order_id,required_at_creation) VALUES(result,required);
    END IF;
    IF saved_address IS NOT NULL THEN
      INSERT INTO commerce.order_saved_addresses VALUES(result,saved_address);
    END IF;
    IF lat IS NOT NULL THEN
      UPDATE commerce.orders SET delivery_latitude=lat,delivery_longitude=lon WHERE id=result;
    END IF;
  END IF;
  RETURN result;
EXCEPTION WHEN SQLSTATE 'BT003' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_mixed_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint, wallet_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_mixed_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint, wallet_minor bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_pickup(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE existing_order bigint; result bigint; pickup jsonb;
BEGIN
    IF (pickup_branch IS NULL) <> (pickup_revision IS NULL)
       OR (pickup_branch IS NOT NULL AND (handover_method IS DISTINCT FROM 'pickup' OR pickup_revision<1)) THEN RETURN -2; END IF;
    PERFORM 1 FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    existing_order := commerce.customer_order_request(subject,request_key);
    IF existing_order>0 THEN
        SELECT location INTO pickup FROM commerce.order_pickup_locations WHERE order_id=existing_order;
        IF (pickup->>'branchId') IS DISTINCT FROM pickup_branch::text
           OR (pickup->>'revision') IS DISTINCT FROM pickup_revision::text THEN RETURN -1; END IF;
    ELSIF pickup_branch IS NOT NULL THEN
        -- Pin the reviewed physical destination until its own Stock is reserved.
        PERFORM 1 FROM merchants.store_branches b
        JOIN geography.service_areas sa ON sa.id=b.service_area_id AND sa.active
        JOIN geography.cities c ON c.id=sa.city_id AND c.active
        WHERE b.store_id=target_store AND b.id=pickup_branch AND b.enabled AND b.pickup_public
          AND b.revision=pickup_revision FOR SHARE OF b,sa,c;
        IF NOT FOUND THEN RETURN -1; END IF;
        SELECT location INTO pickup FROM merchants.available_pickup_branches
        WHERE store_id=target_store AND id=pickup_branch;
        IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
    IF pickup_branch IS NOT NULL THEN
        IF requested_source IS NOT NULL THEN RETURN -2; END IF;
        result := commerce.create_order_on_stock(subject,target_store,request_key,item_ids,quantities,
            handover_method,service_area_id,delivery_address,recipient_name,pickup_branch);
    ELSE
        result := commerce.create_order_with_delivery_source(subject,target_store,request_key,item_ids,quantities,
            handover_method,service_area_id,delivery_address,recipient_name,requested_source);
    END IF;
    IF result>0 AND existing_order<=0 AND pickup IS NOT NULL THEN
        INSERT INTO commerce.order_pickup_locations(order_id,location) VALUES(result,pickup);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_pickup(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_pin(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE existing bigint; result bigint; person bigint; old_lat double precision; old_lon double precision;
BEGIN
 IF (lat IS NULL)<>(lon IS NULL) OR
    (lat IS NOT NULL AND (handover_method IS DISTINCT FROM 'delivery' OR NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))) THEN RETURN -2; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 existing:=commerce.customer_order_request(subject,request_key);
 IF existing>0 THEN
  SELECT o.delivery_latitude,o.delivery_longitude INTO old_lat,old_lon FROM commerce.orders o WHERE o.id=existing;
  IF old_lat IS DISTINCT FROM lat OR old_lon IS DISTINCT FROM lon THEN RETURN -1; END IF;
 END IF;
 result:=commerce.create_order_with_tender(subject,target_store,request_key,item_ids,quantities,handover_method,
  service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision,coupon_code,tender,risk_confirmed);
 IF result>0 AND existing=0 AND lat IS NOT NULL THEN
  UPDATE commerce.orders SET delivery_latitude=lat,delivery_longitude=lon WHERE id=result;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_pin(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_pin(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_saved_address(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE existing bigint; result bigint; person bigint; previous bigint;
BEGIN
 IF saved_address IS NOT NULL AND (saved_address NOT BETWEEN 1 AND 9007199254740991
   OR handover_method IS DISTINCT FROM 'delivery') THEN RETURN -2; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 existing:=commerce.customer_order_request(subject,request_key);
 IF existing>0 THEN
  SELECT s.address_id INTO previous FROM commerce.order_saved_addresses s WHERE s.order_id=existing;
  IF previous IS DISTINCT FROM saved_address THEN RETURN -1; END IF;
 ELSIF saved_address IS NOT NULL THEN
  PERFORM 1 FROM geography.customer_addresses a
   WHERE a.id=saved_address AND a.person_id=person AND a.service_area_id=create_order_with_saved_address.service_area_id
    AND a.address=delivery_address AND a.recipient_name=create_order_with_saved_address.recipient_name
    AND a.latitude IS NOT DISTINCT FROM lat AND a.longitude IS NOT DISTINCT FROM lon
   FOR SHARE;
  IF NOT FOUND THEN RETURN -1; END IF;
 END IF;
 result:=commerce.create_order_with_pin(subject,target_store,request_key,item_ids,quantities,handover_method,
  service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision,coupon_code,
  tender,risk_confirmed,lat,lon);
 IF result>0 AND existing=0 AND saved_address IS NOT NULL THEN
  INSERT INTO commerce.order_saved_addresses(order_id,address_id) VALUES(result,saved_address);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_saved_address(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_saved_address(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean DEFAULT false) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE qualification jsonb; required boolean := false; existing bigint; result bigint; person bigint;
BEGIN
    IF risk_confirmed IS TRUE AND tender IS DISTINCT FROM 'cash' THEN RETURN -2; END IF;
    -- Match guard_checkout_attempt and create_order_on_stock lock ordering.
    -- The Person lock serializes qualification and creation for this Customer.
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    existing := commerce.customer_order_request(subject,request_key);
    IF existing=0 AND tender='cash' THEN
        qualification := commerce.customer_order_qualification(subject);
        IF qualification IS NULL THEN RETURN -4; END IF;
        required := (qualification->>'verifiedSuccessfulOrderCount')::integer < 3;
        IF required AND risk_confirmed IS NOT TRUE THEN RETURN -5; END IF;
    END IF;
    result := commerce.create_order_with_tender_internal(subject,target_store,request_key,item_ids,quantities,
        handover_method,service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,
        pickup_revision,coupon_code,tender);
    IF result>0 AND existing=0 AND tender='cash' AND risk_confirmed IS TRUE THEN
        INSERT INTO commerce.cash_order_confirmations(order_id,required_at_creation) VALUES(result,required)
        ON CONFLICT DO NOTHING;
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_tender_internal(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint; mode text; existing boolean;
BEGIN
    IF tender IS NULL OR tender NOT IN ('wallet','cash') THEN RETURN -2; END IF;
    -- The wrapped order, stock and coupon writes roll back together on mismatch.
    existing := commerce.customer_order_request(subject,request_key)>0;
    result := commerce.create_order_with_coupon(subject,target_store,request_key,item_ids,quantities,
        handover_method,service_area_id,delivery_address,recipient_name,requested_source,
        pickup_branch,pickup_revision,coupon_code);
    IF result<=0 THEN RETURN result; END IF;
    -- A coupon can reduce the captured total to zero after the initial stock
    -- calculation. Roll back the order, reservation and redemption together.
    IF handover_method='delivery' AND EXISTS (
        SELECT FROM commerce.orders WHERE id=result AND total_minor=0
    ) THEN RAISE EXCEPTION 'Delivery requires a positive payable total' USING ERRCODE='BT002'; END IF;
    SELECT coalesce(v.payment_mode,'wallet') INTO mode FROM finance.order_commission_terms t
    LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id WHERE t.order_id=result;
    IF mode IS NULL OR (mode<>tender AND NOT (
        tender='wallet' AND EXISTS (SELECT FROM commerce.orders WHERE id=result AND total_minor=0)
    )) THEN
        RAISE EXCEPTION 'Tender does not match captured terms' USING ERRCODE='BT002';
    END IF;
    IF tender='cash' THEN
        IF NOT EXISTS (SELECT FROM commerce.orders o WHERE o.id=result AND o.delivery_source='bthwani'
                       AND o.handover_method='delivery' AND o.total_minor>0) THEN
            RAISE EXCEPTION 'Cash requires platform delivery' USING ERRCODE='BT002';
        END IF;
        IF existing AND NOT EXISTS (SELECT FROM finance.order_tenders s WHERE s.order_id=result AND s.mode='cash') THEN
            RAISE EXCEPTION 'Missing original cash selection' USING ERRCODE='BT002';
        END IF;
        INSERT INTO finance.order_tenders VALUES(result,'cash') ON CONFLICT DO NOTHING;
    ELSIF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=result) THEN
        RAISE EXCEPTION 'Conflicting tender' USING ERRCODE='BT002';
    END IF;
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT002' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_tender_internal(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_qualification(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'verifiedSuccessfulOrderCount', totals.verified_count,
        'requiresReview', CASE WHEN totals.verified_count = 3 THEN false ELSE EXISTS (
            SELECT FROM commerce.orders o
            WHERE o.customer_person_id=c.person_id AND o.status='completed'
              AND NOT finance.has_verified_order_payment(o.id)
        ) END
    )
    FROM identity.identity_links c
    CROSS JOIN LATERAL (
        SELECT count(*)::integer AS verified_count
        FROM (
            SELECT o.id FROM commerce.orders o
            WHERE o.customer_person_id=c.person_id AND o.status='completed'
              AND finance.has_verified_order_payment(o.id)
            LIMIT 3
        ) verified
    ) totals
    WHERE c.provider_subject=subject;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_qualification(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_qualification(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_request(subject uuid, request_key uuid) RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT COALESCE((
        SELECT o.id FROM commerce.orders o
        JOIN identity.identity_links l ON l.person_id = o.customer_person_id
        WHERE l.provider_subject = subject AND o.request_id = request_key
    ), 0)::bigint;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_request(subject uuid, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_request(subject uuid, request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.enforce_store_city_hours() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE city bigint;
BEGIN
    SELECT platform_city_id INTO city FROM merchants.store_availability
    WHERE store_id=NEW.store_id FOR SHARE;
    IF city IS NULL THEN
        -- Until schedules are enabled, existing stores retain their open behavior.
        IF EXISTS(SELECT FROM geography.city_operating_hours WHERE schedule_enabled) THEN
            RAISE EXCEPTION 'Store platform city must be selected' USING ERRCODE='40001';
        END IF;
        RETURN NEW;
    END IF;
    PERFORM 1 FROM geography.cities WHERE id=city AND active FOR SHARE;
    IF NOT FOUND OR NOT geography.store_allowed_for_city_hours(NEW.store_id,city,NEW.handover_method,now()) THEN
        RAISE EXCEPTION 'Store is outside platform operating hours' USING ERRCODE='40001';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.enforce_store_city_hours() FROM PUBLIC;
