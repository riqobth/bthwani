-- +goose Up
SET LOCAL check_function_bodies = off;
-- +goose StatementBegin
CREATE FUNCTION commerce.ack_after_delivery_review(subject uuid, target_store bigint, target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; review commerce.after_delivery_reviews%ROWTYPE;
BEGIN
    SELECT m.person_id INTO actor FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order AND o.store_id=target_store AND o.status='completed' AND l.provider_subject=subject
    FOR SHARE OF o,so,m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO review FROM commerce.after_delivery_reviews WHERE order_id=target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF review.acknowledged_at IS NULL THEN
        UPDATE commerce.after_delivery_reviews
        SET acknowledged_at=greatest(clock_timestamp(),review.submitted_at),acknowledged_by=actor
        WHERE order_id=target_order RETURNING * INTO STRICT review;
    END IF;
    RETURN commerce.project_after_delivery_review(review);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.active_checkout_attempt(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT commerce.active_checkout_attempt(subject, false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT COALESCE((
        SELECT CASE WHEN include_handover THEN a.reviewed_body
                    ELSE a.reviewed_body - 'handoverMethod' - 'deliveryDestination' - 'deliverySource' - 'pickupSelection' END
        FROM commerce.checkout_attempts a
        JOIN identity.identity_links l ON l.person_id = a.customer_person_id
        WHERE l.provider_subject = subject AND NOT a.closed
        ORDER BY a.request_id LIMIT 1
    ), 'null'::jsonb);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.advance_delivery(target bigint, received boolean) RETURNS bigint
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint;
BEGIN
    UPDATE commerce.orders SET revision=revision+1,
        status=CASE WHEN received THEN 'completed' ELSE status END
    WHERE id=target AND status='ready' RETURNING revision INTO result;
    IF received AND result IS NOT NULL THEN
        PERFORM commerce.finish_order_stock(target,'consumed');
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    required_status text;
    next_status text;
    current_order commerce.orders%ROWTYPE;
BEGIN
    CASE action
        WHEN 'accept' THEN
            required_status := 'pending';
            next_status := 'accepted';
        WHEN 'reject' THEN
            required_status := 'pending';
            next_status := 'rejected';
        WHEN 'mark_ready' THEN
            required_status := 'accepted';
            next_status := 'ready';
        WHEN 'complete' THEN
            required_status := 'ready';
            next_status := 'completed';
        ELSE
            RETURN -1;
    END CASE;

    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id AND l.provider_subject = subject
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE o.store_id = target_store AND o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = next_status THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> required_status THEN
        RETURN -1;
    END IF;

    IF action = 'reject' THEN
        PERFORM commerce.restore_order_stock(target_order);
    ELSIF action='complete' THEN
        PERFORM commerce.finish_order_stock(target_order,'consumed');
    END IF;

    UPDATE commerce.orders
    SET status = next_status, revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.cancel_and_restock(subject uuid, target_order bigint, expected bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    current_order commerce.orders%ROWTYPE;
    cutoff timestamptz;
BEGIN
    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF expected IS NULL THEN RETURN -1; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = 'cancelled' THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> 'pending' THEN
        IF current_order.status <> 'ready' OR current_order.handover_method = 'pickup' THEN
            RETURN -1;
        END IF;
        -- Fulfillment transitions also hold this order lock. Do not release
        -- stock or funds if an offer is active or any Captain is committed.
        cutoff := clock_timestamp();
        IF EXISTS (
            SELECT FROM fulfillment.deliveries d
            WHERE d.order_id = target_order AND d.stage <> 'withdrawn'
              AND NOT (d.stage = 'offered' AND d.offer_expires_at IS NOT NULL AND d.offer_expires_at <= cutoff)
        ) THEN RETURN -1; END IF;
        -- A stale unclaimed offer no longer appears as live progress, but its
        -- historic offer and events remain. This rolls back with any release failure.
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', offer_expires_at = NULL
        WHERE order_id = target_order AND stage = 'offered' AND offer_expires_at <= cutoff;
    END IF;

    PERFORM commerce.restore_order_stock(target_order);

    UPDATE commerce.orders
    SET status = 'cancelled', revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.cancel_customer_order(subject uuid, target_order bigint, expected bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    result bigint;
BEGIN
    result := commerce.cancel_and_restock(subject, target_order, expected);
    IF result > 0 THEN
        PERFORM finance.release_if_held(subject, target_order);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.capture_order_pack_measurement() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 INSERT INTO commerce.order_pack_measurements(order_id,item_id,kind,base_amount)
 SELECT NEW.order_id,NEW.item_id,f.kind,f.base_amount
 FROM inventory.fixed_sale_packs f WHERE f.stock_id=NEW.catalog_stock_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.close_checkout_attempt(subject uuid, request_key uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint;
BEGIN
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    UPDATE commerce.checkout_attempts SET closed=true
    WHERE customer_person_id=person AND request_id=request_key;
    IF NOT FOUND THEN RETURN 0; END IF;
    RETURN 1;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text DEFAULT NULL::text, req_service_area_id bigint DEFAULT NULL::bigint, req_delivery_address text DEFAULT NULL::text, req_recipient_name text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT commerce.create_order_on_stock(subject,target_store,request_key,item_ids,quantities,
        req_handover_method,req_service_area_id,req_delivery_address,req_recipient_name,NULL);
$$;
-- +goose StatementEnd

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
        WHERE s.id IS NULL OR d.demanded>CASE WHEN req_kind IS NULL THEN s.available_qty
          ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END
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

-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_page_ids(subject uuid, requested_state text, before_id bigint) RETURNS bigint[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(array_agg(page.id ORDER BY page.id DESC),'{}'::bigint[])
    FROM (
        SELECT o.id FROM identity.identity_links l
        JOIN commerce.orders o ON o.customer_person_id=l.person_id
        WHERE l.provider_subject=subject
          AND (before_id IS NULL OR o.id<before_id)
          AND CASE requested_state
            WHEN 'all' THEN true
            WHEN 'active' THEN o.status IN ('pending','accepted','ready')
            WHEN 'past' THEN o.status IN ('completed','cancelled','rejected')
            ELSE false END
        ORDER BY o.id DESC LIMIT 21
    ) page;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION commerce.finish_order_stock(target_order bigint, disposition text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    -- Parent locks serialize releases with the same transfers and reservations.
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.catalog_stock_id FROM commerce.order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.stock_id FROM commerce.order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM inventory.finish_reservation(target_order,d.stock_id,disposition)
    FROM (SELECT DISTINCT stock_id FROM commerce.order_items WHERE order_id=target_order) d
    ORDER BY d.stock_id;
    IF disposition='released' THEN
        PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
        FROM (SELECT DISTINCT catalog_stock_id AS stock_id FROM commerce.order_items WHERE order_id=target_order) d
        ORDER BY d.stock_id;
    END IF;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; existing commerce.checkout_attempts%ROWTYPE;
BEGIN
    -- Same Person lock as create_order, held through the caller's transaction.
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    SELECT * INTO existing FROM commerce.checkout_attempts WHERE request_id=request_key;
    IF FOUND THEN
        IF existing.customer_person_id<>person OR existing.reviewed_body<>reviewed THEN RETURN -1; END IF;
        IF existing.closed AND NOT EXISTS(SELECT FROM commerce.orders
            WHERE request_id=request_key AND customer_person_id=person) THEN RETURN -1; END IF;
        RETURN 1;
    END IF;
    -- An attached source must be present in the durable reviewed intent.
    IF reviewed ? 'campaignId' THEN RETURN -1; END IF;
    -- Allow unchanged historical replay even while a new attempt is active.
    IF EXISTS(SELECT FROM commerce.orders WHERE request_id=request_key AND customer_person_id=person) THEN RETURN 1; END IF;
    IF EXISTS(SELECT FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed
        AND (reviewed_body->>'storeId'=reviewed->>'storeId' OR reviewed_body->>'storeId' IS NULL)) THEN RETURN -1; END IF;
    RETURN 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.list_checkout_attempts(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(a.reviewed_body ORDER BY a.request_id),'[]'::jsonb)
    FROM commerce.checkout_attempts a
    JOIN identity.identity_links l ON l.person_id=a.customer_person_id
    WHERE l.provider_subject=subject AND NOT a.closed;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    WITH owner AS (
        SELECT p.id AS person_id FROM identity.identity_links l
        JOIN identity.people p ON p.id=l.person_id
        WHERE l.provider_subject=subject LIMIT 1
    ), recent AS (
        SELECT j.id,j.customer_person_id,j.created_at FROM commerce.checkout_journeys j
        JOIN owner o ON o.person_id=j.customer_person_id
        ORDER BY j.created_at DESC,j.id DESC
        LIMIT least(greatest(coalesce(requested_limit,10),1),20)
    )
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'journeyId',j.id,'createdAt',j.created_at,'stores',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'requestId',a.request_id,'storeId',(a.reviewed_body->>'storeId')::bigint,
                'state',CASE WHEN o.id IS NOT NULL THEN 'recorded' WHEN a.closed THEN 'closed' ELSE 'pending' END,
                'orderId',o.id
            ) ORDER BY a.request_id),'[]'::jsonb)
            FROM commerce.checkout_attempts a
            LEFT JOIN commerce.orders o ON o.request_id=a.request_id AND o.customer_person_id=a.customer_person_id
            WHERE a.journey_id=j.id
        )
    ) ORDER BY j.created_at DESC,j.id DESC),'[]'::jsonb)
    FROM recent j;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer, before_journey uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    WITH owner AS (
        SELECT p.id AS person_id FROM identity.identity_links l
        JOIN identity.people p ON p.id=l.person_id
        WHERE l.provider_subject=subject LIMIT 1
    ), cursor_row AS (
        SELECT j.created_at,j.id FROM commerce.checkout_journeys j
        JOIN owner o ON o.person_id=j.customer_person_id
        WHERE j.id=before_journey
    ), recent AS (
        SELECT j.id,j.customer_person_id,j.created_at FROM commerce.checkout_journeys j
        JOIN owner o ON o.person_id=j.customer_person_id
        WHERE before_journey IS NULL OR (j.created_at,j.id)<(SELECT created_at,id FROM cursor_row)
        ORDER BY j.created_at DESC,j.id DESC
        LIMIT least(greatest(coalesce(requested_limit,10),1),20)
    )
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'journeyId',j.id,'createdAt',j.created_at,'stores',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'requestId',a.request_id,'storeId',(a.reviewed_body->>'storeId')::bigint,
                'state',CASE WHEN o.id IS NOT NULL THEN 'recorded' WHEN a.closed THEN 'closed' ELSE 'pending' END,
                'orderId',o.id
            ) ORDER BY a.request_id),'[]'::jsonb)
            FROM commerce.checkout_attempts a
            LEFT JOIN commerce.orders o ON o.request_id=a.request_id AND o.customer_person_id=a.customer_person_id
            WHERE a.journey_id=j.id
        )
    ) ORDER BY j.created_at DESC,j.id DESC),'[]'::jsonb)
    FROM recent j;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.mark_order_messages_read(subject uuid, target_order bigint, target_store bigint, through_message bigint) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text;
BEGIN
    actor:=commerce.order_message_actor(subject,target_order,target_store);
    IF actor IS NULL THEN RETURN 404; END IF;
    IF NOT EXISTS (SELECT FROM commerce.order_messages WHERE id=through_message AND order_id=target_order) THEN RETURN 404; END IF;
    role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
    INSERT INTO commerce.order_message_reads(order_id,reader_id,reader_role,through_id)
        VALUES(target_order,actor,role_name,through_message)
    ON CONFLICT (order_id,reader_id,reader_role) DO UPDATE
        SET through_id=greatest(commerce.order_message_reads.through_id,excluded.through_id);
    RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.measured_quantity_projection(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('kind',m.kind,'baseUnit',inventory.measured_base_unit(m.kind),
  'requestedBase',m.requested_base,'basisBase',m.basis_base,'rateMinor',m.rate_minor,
  'currency',m.currency,'offerRevision',m.offer_revision::text,'amountMinor',m.amount_minor)
 FROM commerce.order_measured_quantities m WHERE m.order_id=target_order AND m.item_id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.operator_platform_analytics(window_days integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    until_ts timestamptz;
    from_ts timestamptz;
    result jsonb;
BEGIN
    IF window_days IS NULL OR window_days NOT IN (7,30) THEN
        RAISE EXCEPTION 'unsupported platform analytics window' USING ERRCODE='22023';
    END IF;
    until_ts:=statement_timestamp();
    from_ts:=until_ts-make_interval(hours=>window_days*24);
    SELECT jsonb_build_object(
        'days',window_days,
        'from',from_ts,
        'until',until_ts,
        'counts',(
            SELECT jsonb_build_object(
                'pending',count(*) FILTER (WHERE o.status='pending'),
                'accepted',count(*) FILTER (WHERE o.status='accepted'),
                'ready',count(*) FILTER (WHERE o.status='ready'),
                'completed',count(*) FILTER (WHERE o.status='completed'),
                'cancelled',count(*) FILTER (WHERE o.status='cancelled'),
                'rejected',count(*) FILTER (WHERE o.status='rejected'))
            FROM commerce.orders o
            WHERE o.created_at>=from_ts AND o.created_at<until_ts
        ),
        'completedSales',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'currency',s.currency,'orderCount',s.order_count,'totalMinor',s.total_minor) ORDER BY s.currency),'[]'::jsonb)
            FROM (
                SELECT o.currency,count(*)::bigint AS order_count,sum(o.total_minor)::bigint AS total_minor
                FROM commerce.orders o
                WHERE o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY o.currency
            ) s
        ),
        'topStores',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'storeId',t.store_id,
                'storeName',t.store_name,
                'completedOrders',t.completed_orders,
                'currency',t.currency,
                'totalMinor',t.total_minor)
                ORDER BY t.completed_orders DESC,t.store_id ASC,t.currency ASC),'[]'::jsonb)
            FROM (
                SELECT o.store_id,
                       s.name AS store_name,
                       count(*)::bigint AS completed_orders,
                       o.currency,
                       sum(o.total_minor)::bigint AS total_minor
                FROM commerce.orders o
                JOIN merchants.stores s ON s.id=o.store_id
                WHERE o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY o.store_id,s.name,o.currency
                ORDER BY completed_orders DESC,o.store_id ASC,o.currency ASC
                LIMIT 5
            ) t
        ),
        'platform',jsonb_build_object(
            'publishedStores',(SELECT count(*)::bigint FROM merchants.direct_stores),
            'pendingStores',(SELECT count(*)::bigint FROM operators.submitted_stores),
            'activeCaptains',(SELECT count(*)::bigint FROM fulfillment.captains WHERE active),
            'openSupportCases',(SELECT count(*)::bigint FROM support.cases WHERE state='open'),
            'unsettledOrders',(SELECT count(*)::bigint FROM finance.operator_unsettled_orders)
        )
    ) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.order_message_actor(subject uuid, target_order bigint, target_store bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
    IF target_store IS NULL THEN
        SELECT l.person_id INTO actor FROM commerce.orders o
        JOIN identity.identity_links l ON l.person_id=o.customer_person_id
        WHERE o.id=target_order AND l.provider_subject=subject FOR SHARE OF o,l;
    ELSE
        SELECT m.person_id INTO actor FROM commerce.orders o
        JOIN merchants.store_owners so ON so.store_id=o.store_id
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
        WHERE o.id=target_order AND o.store_id=target_store AND l.provider_subject=subject
        FOR SHARE OF o,so,m,l,g;
    END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd

CREATE TABLE commerce.order_messages (
    id bigint NOT NULL,
    order_id bigint NOT NULL,
    sender_id bigint NOT NULL,
    sender_role text NOT NULL,
    request_id uuid NOT NULL,
    body text NOT NULL,
    sent_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT order_messages_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 1000) AND (body = btrim(body)) AND (body !~ '[[:cntrl:]]'::text))),
    CONSTRAINT order_messages_sender_role_check CHECK ((sender_role = ANY (ARRAY['customer'::text, 'merchant'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION commerce.order_message_json(m commerce.order_messages) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('id',m.id,'role',m.sender_role,'body',m.body,'sentAt',m.sent_at)
        || CASE WHEN EXISTS(SELECT 1 FROM commerce.order_message_audio a WHERE a.message_id=m.id)
                THEN '{"audio":true}'::jsonb ELSE '{}'::jsonb END
        || CASE WHEN EXISTS(SELECT 1 FROM commerce.order_message_documents d WHERE d.message_id=m.id)
                THEN '{"document":true}'::jsonb ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.order_message_notification_history(subject uuid, target_store bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; result jsonb;
BEGIN
    IF target_store IS NULL THEN
        SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
        role_name:='customer';
    ELSE
        SELECT m.person_id INTO actor FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id=target_store AND l.provider_subject=subject
        FOR SHARE OF so,m,l,g;
        role_name:='merchant';
    END IF;
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    WITH page AS MATERIALIZED (
        SELECT m.id,m.order_id,m.sent_at,coalesce(r.through_id>=m.id,false) AS is_read
        FROM commerce.order_messages m JOIN commerce.orders o ON o.id=m.order_id
        LEFT JOIN commerce.order_message_reads r ON r.order_id=o.id AND r.reader_id=actor AND r.reader_role=role_name
        WHERE m.sender_role<>role_name AND (before_id IS NULL OR m.id<before_id)
          AND ((target_store IS NULL AND o.customer_person_id=actor) OR (target_store IS NOT NULL AND o.store_id=target_store))
        ORDER BY m.id DESC LIMIT 21
    )
    SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id',p.id,'orderId',p.order_id,'sentAt',p.sent_at,'read',p.is_read) ORDER BY p.id DESC)
        FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),
        'more',(SELECT count(*)>20 FROM page)) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.preserve_measured_evidence() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN RAISE EXCEPTION 'Measured evidence is immutable' USING ERRCODE='23514'; END;
$$;
-- +goose StatementEnd

CREATE TABLE commerce.after_delivery_reviews (
    order_id bigint NOT NULL,
    reason text NOT NULL,
    submitted_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    acknowledged_at timestamp with time zone,
    acknowledged_by bigint,
    CONSTRAINT after_delivery_reviews_check CHECK (((acknowledged_at IS NULL) = (acknowledged_by IS NULL))),
    CONSTRAINT after_delivery_reviews_check1 CHECK (((acknowledged_at IS NULL) OR (acknowledged_at >= submitted_at))),
    CONSTRAINT after_delivery_reviews_reason_check CHECK ((reason = ANY (ARRAY['missing_item'::text, 'wrong_item'::text, 'damaged_item'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION commerce.project_after_delivery_review(r commerce.after_delivery_reviews) RETURNS jsonb
    LANGUAGE sql STABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('orderId',r.order_id,'reason',r.reason,
        'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.read_checkout_journey(subject uuid, journey_key uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce((
        SELECT jsonb_build_object('journeyId',j.id,'stores',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'requestId',a.request_id,'storeId',(a.reviewed_body->>'storeId')::bigint,
                'state',CASE WHEN o.id IS NOT NULL THEN 'recorded' WHEN a.closed THEN 'closed' ELSE 'pending' END,
                'orderId',o.id
            ) ORDER BY a.request_id),'[]'::jsonb)
            FROM commerce.checkout_attempts a
            LEFT JOIN commerce.orders o ON o.request_id=a.request_id AND o.customer_person_id=a.customer_person_id
            WHERE a.journey_id=j.id
        )) FROM commerce.checkout_journeys j
        JOIN identity.identity_links l ON l.person_id=j.customer_person_id
        WHERE l.provider_subject=subject AND (journey_key IS NULL OR j.id=journey_key)
        ORDER BY j.created_at DESC,j.id DESC LIMIT 1
    ),'null'::jsonb);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_audio(subject uuid, target_order bigint, target_store bigint, target_message bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
    IF commerce.order_message_actor(subject,target_order,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
    SELECT jsonb_build_object('mediaType',a.media_type,'base64',replace(encode(a.content,'base64'),E'\n',''))
        INTO result FROM commerce.order_message_audio a JOIN commerce.order_messages m ON m.id=a.message_id
        WHERE m.order_id=target_order AND m.id=target_message;
    IF result IS NULL THEN RETURN '404'::jsonb; END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_document(subject uuid, target_order bigint, target_store bigint, target_message bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
    IF commerce.order_message_actor(subject,target_order,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
    SELECT jsonb_build_object('base64',replace(encode(d.content,'base64'),E'\n',''))
        INTO result FROM commerce.order_message_documents d JOIN commerce.order_messages m ON m.id=d.message_id
        WHERE m.order_id=target_order AND m.id=target_message;
    IF result IS NULL THEN RETURN '404'::jsonb; END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_messages(subject uuid, target_order bigint, target_store bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
    IF commerce.order_message_actor(subject,target_order,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
    WITH page AS MATERIALIZED (
        SELECT * FROM commerce.order_messages WHERE order_id=target_order
          AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51
    )
    SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(commerce.order_message_json(p::commerce.order_messages) ORDER BY p.id DESC)
        FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
        'more',(SELECT count(*)>50 FROM page)) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.record_measured_return_inspection(subject uuid, target_store bigint, target_order bigint, target_item bigint, kind text, received_base integer, action text, observed_condition text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE result jsonb; m commerce.order_measured_quantities%ROWTYPE; receipt commerce.measured_return_receipts%ROWTYPE;
BEGIN
 -- Scope and lock authorization before revealing physical evidence.
 PERFORM 1 FROM commerce.orders o JOIN commerce.order_items oi ON oi.order_id=o.id AND oi.item_id=target_item
 JOIN merchants.store_owners so ON so.store_id=o.store_id
 JOIN merchants.merchants merchant ON merchant.id=so.merchant_id AND merchant.state='active'
 JOIN identity.identity_links l ON l.person_id=merchant.person_id
 JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=merchant.person_id AND g.revoked_at IS NULL
 WHERE o.id=target_order AND o.store_id=target_store AND o.status='completed' AND l.provider_subject=subject
 FOR SHARE OF o,oi,so,merchant,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO m FROM commerce.order_measured_quantities WHERE order_id=target_order AND item_id=target_item;
 IF NOT FOUND OR m.kind IS DISTINCT FROM kind OR m.requested_base IS DISTINCT FROM received_base
 THEN RETURN '404'::jsonb; END IF;
 IF action='inspect' AND NOT EXISTS(SELECT FROM commerce.measured_return_receipts mr
   WHERE mr.order_id=target_order AND mr.item_id=target_item AND mr.kind=$5 AND mr.received_base=m.requested_base)
 THEN RETURN '409'::jsonb; END IF;
 result:=commerce.record_return_inspection_legacy(subject,target_store,target_order,target_item,action,
   CASE WHEN action='receive' THEN 1 ELSE NULL END,observed_condition);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 IF action='receive' THEN
  INSERT INTO commerce.measured_return_receipts VALUES(target_order,target_item,m.kind,m.requested_base)
   ON CONFLICT(order_id,item_id) DO NOTHING;
  SELECT * INTO STRICT receipt FROM commerce.measured_return_receipts WHERE order_id=target_order AND item_id=target_item;
  IF (receipt.kind,receipt.received_base) IS DISTINCT FROM (m.kind,m.requested_base)
  THEN RAISE EXCEPTION 'Conflicting measured return' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.record_return_inspection(subject uuid, target_store bigint, target_order bigint, target_item bigint, action text, units integer, observed_condition text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order AND item_id=target_item)
 THEN RETURN '404'::jsonb; END IF;
 RETURN commerce.record_return_inspection_legacy(subject,target_store,target_order,target_item,action,units,observed_condition);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.record_return_inspection_legacy(subject uuid, target_store bigint, target_order bigint, target_item bigint, action text, units integer, observed_condition text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; sold_units integer; report commerce.after_delivery_reviews%ROWTYPE;
    intake commerce.return_inspections%ROWTYPE;
BEGIN
    IF action='receive' THEN
        IF units IS NULL OR units NOT BETWEEN 1 AND 10000 OR observed_condition IS NOT NULL
        THEN RETURN '400'::jsonb; END IF;
    ELSIF action='inspect' THEN
        IF units IS NOT NULL OR observed_condition IS NULL
          OR observed_condition NOT IN ('damaged','different_item','apparently_intact','inconclusive')
        THEN RETURN '400'::jsonb; END IF;
    ELSE RETURN '400'::jsonb;
    END IF;

    SELECT m.person_id,oi.quantity INTO actor,sold_units
    FROM commerce.orders o
    JOIN commerce.order_items oi ON oi.order_id=o.id AND oi.item_id=target_item
    JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order AND o.store_id=target_store AND o.status='completed' AND l.provider_subject=subject
    FOR SHARE OF o,oi,so,m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO report FROM commerce.after_delivery_reviews WHERE order_id=target_order FOR SHARE;
    IF NOT FOUND OR report.acknowledged_at IS NULL OR report.reason='missing_item' THEN RETURN '409'::jsonb; END IF;

    IF action='receive' THEN
        IF units>sold_units THEN RETURN '409'::jsonb; END IF;
        INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_by,received_at)
        VALUES(target_order,target_item,units,actor,greatest(clock_timestamp(),report.acknowledged_at))
        ON CONFLICT (order_id,item_id) DO NOTHING;
    END IF;
    SELECT * INTO intake FROM commerce.return_inspections
    WHERE order_id=target_order AND item_id=target_item FOR UPDATE;
    IF NOT FOUND THEN RETURN '409'::jsonb; END IF;

    IF action='receive' THEN
        IF intake.quantity<>units THEN RETURN '409'::jsonb; END IF;
    ELSIF intake.condition IS NULL THEN
        UPDATE commerce.return_inspections
        SET condition=observed_condition,inspected_at=greatest(clock_timestamp(),intake.received_at),inspected_by=actor
        WHERE order_id=target_order AND item_id=target_item;
    ELSIF intake.condition<>observed_condition THEN RETURN '409'::jsonb;
    END IF;
    RETURN (SELECT detail FROM commerce.return_inspection_projection WHERE order_id=target_order AND item_id=target_item);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.release_coupon_on_order_close() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    PERFORM promotions.release_order_coupon(NEW.id);
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.request_after_delivery_review(subject uuid, target bigint, reported_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE order_state text; review commerce.after_delivery_reviews%ROWTYPE;
BEGIN
    IF reported_reason IS NULL OR reported_reason NOT IN ('missing_item','wrong_item','damaged_item')
    THEN RETURN '400'::jsonb; END IF;

    SELECT o.status INTO order_state FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE l.provider_subject=subject AND o.id=target FOR UPDATE OF o FOR SHARE OF l;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF order_state<>'completed' THEN RETURN '409'::jsonb; END IF;

    INSERT INTO commerce.after_delivery_reviews(order_id,reason) VALUES(target,reported_reason)
    ON CONFLICT (order_id) DO NOTHING;
    SELECT * INTO STRICT review FROM commerce.after_delivery_reviews WHERE order_id=target;
    IF review.reason<>reported_reason THEN RETURN '409'::jsonb; END IF;
    RETURN commerce.project_after_delivery_review(review);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.restore_order_stock(target_order bigint) RETURNS void
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT commerce.finish_order_stock(target_order,'released');
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE person bigint; target_store text := reviewed->>'storeId'; existing commerce.checkout_attempts%ROWTYPE;
BEGIN
    IF target_store IS NULL OR target_store !~ '^[1-9][0-9]{0,15}$' THEN RETURN -1; END IF;
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    SELECT * INTO existing FROM commerce.checkout_attempts WHERE request_id=request_key;
    IF FOUND THEN
        IF existing.customer_person_id=person AND NOT existing.closed AND existing.reviewed_body=reviewed THEN RETURN 1; END IF;
        RETURN -1;
    END IF;
    IF EXISTS(SELECT FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed
                  AND (reviewed_body->>'storeId'=target_store OR reviewed_body->>'storeId' IS NULL))
       OR (SELECT count(*) FROM commerce.checkout_attempts WHERE customer_person_id=person AND NOT closed)>=20
       OR EXISTS(SELECT FROM commerce.orders WHERE request_id=request_key) THEN RETURN -1; END IF;
    INSERT INTO commerce.checkout_attempts(request_id,customer_person_id,reviewed_body)
    VALUES(request_key,person,reviewed);
    RETURN 1;
EXCEPTION WHEN unique_violation THEN RETURN -1;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.save_checkout_journey_store(subject uuid, journey_key uuid, request_key uuid, reviewed jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; existing_journey uuid; result bigint;
BEGIN
    IF journey_key IS NULL OR journey_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN -1; END IF;
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    IF EXISTS (SELECT FROM commerce.checkout_journeys WHERE id=journey_key AND customer_person_id<>person) THEN RETURN -1; END IF;
    SELECT journey_id INTO existing_journey FROM commerce.checkout_attempts WHERE request_id=request_key AND customer_person_id=person;
    IF existing_journey IS DISTINCT FROM journey_key THEN
        IF existing_journey IS NOT NULL OR (SELECT count(*) FROM commerce.checkout_attempts WHERE journey_id=journey_key)>=40 THEN RETURN -1; END IF;
    END IF;
    result := commerce.save_checkout_attempt(subject,request_key,reviewed);
    IF result<>1 THEN RETURN result; END IF;
    INSERT INTO commerce.checkout_journeys(id,customer_person_id) VALUES(journey_key,person) ON CONFLICT (id) DO NOTHING;
    -- Roll back even an earlier successful child save if concurrent ownership
    -- of this client-chosen group key belongs to another Person.
    IF NOT EXISTS (SELECT FROM commerce.checkout_journeys WHERE id=journey_key AND customer_person_id=person) THEN
        RAISE unique_violation;
    END IF;
    UPDATE commerce.checkout_attempts SET journey_id=journey_key
    WHERE request_id=request_key AND customer_person_id=person AND journey_id IS NULL;
    RETURN 1;
EXCEPTION WHEN unique_violation THEN RETURN -1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE; result jsonb; stored commerce.order_message_audio%ROWTYPE;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
       OR media IS NULL OR media NOT IN ('audio/mp4','audio/webm','audio/ogg')
       OR content IS NULL OR octet_length(content) NOT BETWEEN 12 AND 1048576 THEN RETURN '400'::jsonb; END IF;
    actor:=commerce.order_message_actor(subject,target_order,target_store);
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
    PERFORM pg_advisory_xact_lock(81080, (target_order % 2147483647)::integer);
    SELECT * INTO existing FROM commerce.order_messages WHERE order_id=target_order
        AND sender_id=actor AND sender_role=role_name AND request_id=request_key;
    IF FOUND THEN
        SELECT * INTO stored FROM commerce.order_message_audio WHERE message_id=existing.id;
        IF NOT FOUND OR stored.media_type<>media OR stored.content<>content THEN RETURN '409'::jsonb; END IF;
        RETURN commerce.order_message_json(existing);
    END IF;
    result:=commerce.send_order_message(subject,target_order,target_store,request_key,'رسالة صوتية');
    IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
    INSERT INTO commerce.order_message_audio(message_id,media_type,content)
        VALUES ((result->>'id')::bigint,media,content);
    SELECT * INTO existing FROM commerce.order_messages WHERE id=(result->>'id')::bigint;
    RETURN commerce.order_message_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.send_order_document(subject uuid, target_order bigint, target_store bigint, request_key uuid, content bytea) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE; stored bytea; result jsonb;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
       OR content IS NULL OR octet_length(content) NOT BETWEEN 12 AND 1048576 THEN RETURN '400'::jsonb; END IF;
    IF substring(content from 1 for 5)<>decode('255044462d','hex')
       OR position(decode('2525454f46','hex') in substring(content from greatest(1,octet_length(content)-1023)))=0 THEN
        RETURN '400'::jsonb;
    END IF;
    actor:=commerce.order_message_actor(subject,target_order,target_store);
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
    PERFORM pg_advisory_xact_lock(81080,(target_order % 2147483647)::integer);
    SELECT * INTO existing FROM commerce.order_messages WHERE order_id=target_order
        AND sender_id=actor AND sender_role=role_name AND request_id=request_key;
    IF FOUND THEN
        SELECT d.content INTO stored FROM commerce.order_message_documents d WHERE d.message_id=existing.id;
        IF NOT FOUND OR stored<>content THEN RETURN '409'::jsonb; END IF;
        RETURN commerce.order_message_json(existing);
    END IF;
    result:=commerce.send_order_message(subject,target_order,target_store,request_key,'مستند PDF');
    IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
    INSERT INTO commerce.order_message_documents(message_id,content) VALUES ((result->>'id')::bigint,content);
    SELECT * INTO existing FROM commerce.order_messages WHERE id=(result->>'id')::bigint;
    RETURN commerce.order_message_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.send_order_message(subject uuid, target_order bigint, target_store bigint, request_key uuid, message text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE; order_state text;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
       message IS NULL OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message)
       OR message ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
    actor:=commerce.order_message_actor(subject,target_order,target_store);
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
    -- Serialize sends on this order without upgrading the shared order lock.
    PERFORM pg_advisory_xact_lock(81080, (target_order % 2147483647)::integer);
    SELECT * INTO existing FROM commerce.order_messages WHERE order_id=target_order
        AND sender_id=actor AND sender_role=role_name AND request_id=request_key;
    IF FOUND THEN
        IF existing.body<>message THEN RETURN '409'::jsonb; END IF;
        RETURN commerce.order_message_json(existing);
    END IF;
    SELECT status INTO order_state FROM commerce.orders WHERE id=target_order;
    IF order_state NOT IN ('pending','accepted','ready') THEN RETURN '409'::jsonb; END IF;
    INSERT INTO commerce.order_messages(order_id,sender_id,sender_role,request_id,body)
        VALUES(target_order,actor,role_name,request_key,message) RETURNING * INTO existing;
    RETURN commerce.order_message_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_activity(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'storeId',p->'storeId',
        'from',p->'from',
        'until',p->'until',
        'counts',p->'counts')
    FROM commerce.store_performance(subject,target_store,7) AS p
    WHERE p IS NOT NULL;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_attention(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
    WITH permitted AS MATERIALIZED (
        SELECT EXISTS (SELECT 1 FROM merchants.owner_availability
            WHERE provider_subject=subject AND store_id=target_store) AS allowed
    ), candidates AS (
        SELECT o.id FROM commerce.orders o
        WHERE (SELECT allowed FROM permitted) AND o.store_id=target_store
          AND o.status IN ('pending','accepted','ready')
        UNION
        SELECT o.id FROM commerce.orders o JOIN commerce.after_delivery_reviews r ON r.order_id=o.id
        WHERE (SELECT allowed FROM permitted) AND o.store_id=target_store AND o.status='completed'
          AND r.acknowledged_at IS NULL
        UNION
        SELECT o.id FROM commerce.orders o JOIN commerce.return_inspections r ON r.order_id=o.id
        WHERE (SELECT allowed FROM permitted) AND o.store_id=target_store AND o.status='completed'
          AND r.inspected_at IS NULL
    ), classified AS (
        SELECT o.id, CASE
            WHEN o.status='pending' THEN 'accept'
            WHEN o.status='ready' AND o.delivery_status='assigned' THEN 'custody'
            WHEN o.status='completed' AND o.after_delivery_review IS NOT NULL
              AND o.after_delivery_review->>'acknowledgedAt' IS NULL THEN 'report'
            WHEN o.status='completed' AND o.after_delivery_review->>'acknowledgedAt' IS NOT NULL
              AND o.after_delivery_review->>'reason'<>'missing_item'
              AND EXISTS (SELECT 1 FROM commerce.return_inspections r WHERE r.order_id=o.id AND r.inspected_at IS NULL)
              THEN 'inspect'
            WHEN o.status='accepted' THEN 'prepare'
            WHEN o.status='ready' AND o.handover_method='pickup' AND o.delivery_status='' THEN 'pickup'
            WHEN o.status='ready' AND o.handover_method='delivery' AND o.delivery_source='bthwani'
              AND o.delivery_status IN ('','expired','withdrawn') THEN 'dispatch'
        END AS reason
        FROM candidates c JOIN commerce.store_orders o ON o.id=c.id
        WHERE o.provider_subject=subject AND o.store_id=target_store
    ), ranked AS (
        SELECT id,reason,array_position(ARRAY['accept','custody','report','inspect','prepare','pickup','dispatch'],reason) AS priority
        FROM classified WHERE reason IS NOT NULL
        ORDER BY priority,id LIMIT 6
    ), shown AS (
        SELECT * FROM ranked ORDER BY priority,id LIMIT 5
    )
    SELECT CASE WHEN (SELECT allowed FROM permitted) THEN jsonb_build_object(
        'storeId',target_store,'asOf',statement_timestamp(),
        'items',coalesce((SELECT jsonb_agg(jsonb_build_object('orderId',id,'reason',reason)
            ORDER BY priority,id) FROM shown),'[]'::jsonb),
        'more',(SELECT count(*)>5 FROM ranked)
    ) END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_page_ids(subject uuid, target_store bigint, requested_state text, before_id bigint) RETURNS bigint[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    WITH owned AS MATERIALIZED (
        SELECT EXISTS (
            SELECT 1 FROM merchants.store_owners so
            JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
            JOIN identity.identity_links l ON l.person_id=m.person_id
            JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=so.store_id AND g.revoked_at IS NULL
            WHERE so.store_id=target_store AND l.provider_subject=subject
        ) AS allowed
    ), candidates AS (
        (SELECT o.id FROM commerce.orders o
        WHERE (SELECT allowed FROM owned) AND o.store_id=target_store AND (before_id IS NULL OR o.id<before_id)
          AND CASE requested_state
            WHEN 'all' THEN true
            WHEN 'pending' THEN o.status='pending'
            WHEN 'active' THEN o.status IN ('pending','accepted','ready')
            WHEN 'past' THEN o.status IN ('completed','cancelled','rejected')
            ELSE false END
        ORDER BY o.id DESC LIMIT 21)
        UNION ALL
        (SELECT o.id FROM commerce.orders o
        JOIN (
            SELECT order_id FROM commerce.after_delivery_reviews WHERE acknowledged_at IS NULL
            UNION
            SELECT order_id FROM commerce.return_inspections WHERE inspected_at IS NULL
        ) pending ON pending.order_id=o.id
        WHERE requested_state='follow_up' AND (SELECT allowed FROM owned)
          AND o.store_id=target_store AND o.status='completed' AND (before_id IS NULL OR o.id<before_id)
        ORDER BY o.id DESC LIMIT 21)
    )
    SELECT coalesce(array_agg(page.id ORDER BY page.id DESC),'{}'::bigint[])
    FROM (SELECT id FROM candidates ORDER BY id DESC LIMIT 21) page;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.store_performance(subject uuid, target_store bigint, window_days integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    until_ts timestamptz;
    from_ts timestamptz;
    result jsonb;
BEGIN
    IF window_days IS NULL OR window_days NOT IN (7,30) THEN
        RAISE EXCEPTION 'unsupported store performance window' USING ERRCODE='22023';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=so.store_id AND g.revoked_at IS NULL
        WHERE so.store_id=target_store AND l.provider_subject=subject
    ) THEN
        RETURN NULL;
    END IF;
    until_ts:=statement_timestamp();
    from_ts:=until_ts-make_interval(hours=>window_days*24);
    SELECT jsonb_build_object(
        'storeId',target_store,
        'days',window_days,
        'from',from_ts,
        'until',until_ts,
        'counts',(
            SELECT jsonb_build_object(
                'pending',count(*) FILTER (WHERE o.status='pending'),
                'accepted',count(*) FILTER (WHERE o.status='accepted'),
                'ready',count(*) FILTER (WHERE o.status='ready'),
                'completed',count(*) FILTER (WHERE o.status='completed'),
                'cancelled',count(*) FILTER (WHERE o.status='cancelled'),
                'rejected',count(*) FILTER (WHERE o.status='rejected'))
            FROM commerce.orders o
            WHERE o.store_id=target_store AND o.created_at>=from_ts AND o.created_at<until_ts
        ),
        'completedSales',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'currency',s.currency,'orderCount',s.order_count,'totalMinor',s.total_minor) ORDER BY s.currency),'[]'::jsonb)
            FROM (
                SELECT o.currency,count(*)::bigint AS order_count,sum(o.total_minor)::bigint AS total_minor
                FROM commerce.orders o
                WHERE o.store_id=target_store AND o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY o.currency
            ) s
        ),
        'topItems',(
            SELECT coalesce(jsonb_agg(
                jsonb_build_object('itemId',t.item_id,'title',t.title,'unit',t.unit,
                    'quantity',t.quantity,'orderCount',t.order_count)
                || CASE WHEN t.kind IS NULL THEN '{}'::jsonb
                        ELSE jsonb_build_object('measurementKind',t.kind) END
                ORDER BY t.order_count DESC,t.item_id ASC,t.title ASC,t.unit ASC,t.kind ASC
            ),'[]'::jsonb)
            FROM (
                SELECT oi.item_id,oi.title,
                       CASE WHEN mq.kind IS NULL THEN oi.unit
                            ELSE inventory.measured_base_unit(mq.kind) END AS unit,
                       mq.kind,
                       sum(CASE WHEN mq.kind IS NULL THEN oi.quantity
                                ELSE mq.requested_base END)::bigint AS quantity,
                       count(DISTINCT o.id)::bigint AS order_count
                FROM commerce.order_items oi
                JOIN commerce.orders o ON o.id=oi.order_id
                LEFT JOIN commerce.order_measured_quantities mq
                  ON mq.order_id=oi.order_id AND mq.item_id=oi.item_id
                WHERE o.store_id=target_store AND o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY oi.item_id,oi.title,
                         CASE WHEN mq.kind IS NULL THEN oi.unit
                              ELSE inventory.measured_base_unit(mq.kind) END,
                         mq.kind
                ORDER BY order_count DESC,oi.item_id ASC,oi.title ASC,unit ASC,mq.kind ASC
                LIMIT 5
            ) t
        )
    ) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint; needs_pickup boolean; blocked_delivery boolean; ord commerce.orders%ROWTYPE; actor bigint;
BEGIN
 IF action='replace_expired_lots' THEN
  actor:=inventory.purchase_actor(subject,target_store);
  IF actor IS NULL THEN RETURN 0; END IF;
  SELECT * INTO ord FROM commerce.orders WHERE id=target_order AND store_id=target_store FOR UPDATE;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF expected IS NULL THEN RETURN -1; END IF;
  IF ord.revision<>expected THEN
   IF ord.revision-1=expected AND EXISTS(SELECT FROM inventory.expired_hold_replacements
      WHERE order_id=target_order AND expected_revision=expected AND actor_id=actor)
   THEN RETURN ord.revision; END IF;
   RETURN -1;
  END IF;
  IF ord.status NOT IN ('pending','accepted','ready') OR ord.revision=9223372036854775807 OR
   EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND stage NOT IN ('withdrawn','offered'))
  THEN RETURN -1; END IF;
  IF NOT inventory.replace_expired_order_lots(target_order,expected,actor) THEN RETURN -1; END IF;
  UPDATE commerce.orders SET revision=revision+1 WHERE id=target_order;
  RETURN expected+1;
 END IF;
 IF action IN ('mark_ready','complete') THEN
  -- Authorize before reporting stock conflicts. Replays still use the original transition.
  SELECT o.* INTO ord FROM commerce.orders o
   JOIN merchants.store_owners so ON so.store_id=o.store_id
   JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
   JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
   WHERE o.id=target_order AND o.store_id=target_store FOR UPDATE OF o;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF ord.revision=expected AND inventory.has_expired_order_lots(target_order) THEN RETURN -1; END IF;
 END IF;
 IF action IN ('authorize','reoffer') THEN
  RETURN fulfillment.transition(subject,target_order,expected,action,target_store);
 END IF;
 IF action='complete' THEN
  SELECT o.status='ready' AND o.total_minor>0 AND o.handover_method IS NULL,
         o.handover_method='delivery'
  INTO needs_pickup,blocked_delivery
  FROM commerce.orders o JOIN commerce.store_orders s ON s.id=o.id
  WHERE o.id=target_order AND s.store_id=target_store AND s.provider_subject=subject FOR UPDATE OF o;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF blocked_delivery THEN RETURN -1; END IF;
  IF needs_pickup THEN
   PERFORM 1 FROM merchants.store_availability WHERE store_id=target_store AND pickup_enabled FOR SHARE;
   IF NOT FOUND THEN RETURN -1; END IF;
  END IF;
  IF EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND stage NOT IN ('withdrawn','offered')) THEN RETURN -1; END IF;
 END IF;
 result:=commerce.apply_store_transition(subject,target_store,target_order,expected,action);
 IF result>0 AND action='reject' THEN PERFORM finance.release_if_held(subject,target_order); END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.unread_order_messages(subject uuid, target_store bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; result jsonb;
BEGIN
    IF target_store IS NULL THEN
        SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
        role_name:='customer';
    ELSE
        SELECT m.person_id INTO actor FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id=target_store AND l.provider_subject=subject
        FOR SHARE OF so,m,l,g;
        role_name:='merchant';
    END IF;
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    WITH unread AS (
        SELECT o.id AS order_id,max(m.id) AS latest_id,count(*) AS unread_count
        FROM commerce.orders o JOIN commerce.order_messages m ON m.order_id=o.id AND m.sender_role<>role_name
        LEFT JOIN commerce.order_message_reads r ON r.order_id=o.id AND r.reader_id=actor AND r.reader_role=role_name
        WHERE ((target_store IS NULL AND o.customer_person_id=actor) OR (target_store IS NOT NULL AND o.store_id=target_store))
          AND (r.through_id IS NULL OR m.id>r.through_id)
        GROUP BY o.id
    ), page AS MATERIALIZED (
        SELECT * FROM unread WHERE before_id IS NULL OR latest_id<before_id ORDER BY latest_id DESC LIMIT 21
    )
    SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'orderId',p.order_id,'latestId',p.latest_id,'count',p.unread_count) ORDER BY p.latest_id DESC)
        FROM (SELECT * FROM page ORDER BY latest_id DESC LIMIT 20) p),'[]'::jsonb),
        'more',(SELECT count(*)>20 FROM page)) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
