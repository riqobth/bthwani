-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.validate_public_discount(request_key uuid, target_order bigint, supplied_code text) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE body jsonb; review jsonb; chosen jsonb; ord commerce.orders; coupon bigint; campaign bigint; at_time timestamptz;
BEGIN
 SELECT * INTO ord FROM commerce.orders WHERE id=target_order;
 SELECT a.reviewed_body INTO body FROM commerce.checkout_attempts a
 JOIN commerce.orders o ON o.customer_person_id=a.customer_person_id
 WHERE a.request_id=request_key AND o.id=target_order;
 -- Direct commands also pass the public campaign fence. An unreviewed
 -- explicit code is treated as a private selection and checked below.
 IF body IS NULL THEN body:=jsonb_strip_nulls(jsonb_build_object('couponCode',supplied_code)); END IF;
 review:=body->'automaticDiscountReview';
 IF review IS NULL AND body ? 'couponCode' THEN
  IF supplied_code IS DISTINCT FROM upper(btrim(body->>'couponCode')) THEN
   RAISE EXCEPTION 'Coupon code changed' USING ERRCODE='40001'; END IF;
  -- Campaign creation takes a shared lock on the coupon. Classify it only
  -- after acquiring the exclusive lock used by redemption.
  SELECT k.id INTO coupon FROM promotions.coupons k
   WHERE k.store_id=ord.store_id AND k.code=supplied_code FOR UPDATE;
  IF NOT FOUND OR EXISTS(SELECT FROM promotions.campaigns c WHERE c.store_id=ord.store_id AND c.coupon_id=coupon)
  THEN RAISE EXCEPTION 'Public campaign requires automatic review' USING ERRCODE='40001'; END IF;
  RETURN;
 END IF;
 IF review IS NOT NULL AND review->>'code' IS DISTINCT FROM supplied_code THEN
  RAISE EXCEPTION 'Discount code changed' USING ERRCODE='40001';
 END IF;
 -- Lock in the same order as apply_order_coupon. The time is captured after
 -- waiting for both locks, so an expired or exhausted campaign cannot be used.
 IF supplied_code IS NOT NULL THEN
  SELECT k.id INTO coupon FROM promotions.coupons k
   WHERE k.store_id=ord.store_id AND k.code=supplied_code FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Discount unavailable' USING ERRCODE='40001'; END IF;
  SELECT c.id INTO campaign FROM promotions.campaigns c
   WHERE c.store_id=ord.store_id AND c.coupon_id=coupon FOR UPDATE;
 END IF;
 at_time:=clock_timestamp();
 chosen:=promotions.best_public_discount(ord.store_id,ord.total_minor,ord.currency,at_time);
 IF chosen IS NULL THEN
  IF supplied_code IS NOT NULL OR review IS NOT NULL AND review IS DISTINCT FROM '{"discountMinor":0}'::jsonb THEN
   RAISE EXCEPTION 'Public discount changed' USING ERRCODE='40001'; END IF;
 ELSE
  IF review IS NULL OR review IS DISTINCT FROM jsonb_build_object('campaignId',chosen->'campaignId',
    'code',chosen->'code','discountMinor',chosen->'discountMinor') OR supplied_code IS DISTINCT FROM chosen->>'code'
  THEN RAISE EXCEPTION 'Public discount changed' USING ERRCODE='40001'; END IF;
 END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.validate_public_discount(request_key uuid, target_order bigint, supplied_code text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_with_coupon(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE norm_code text; existing_order bigint; existing_code text; result bigint;
 fee jsonb; policy jsonb; review jsonb; order_currency text; qualifying bigint; minimum bigint; free bigint;
BEGIN
 IF coupon_code IS NOT NULL THEN
  norm_code:=upper(btrim(coupon_code));
  IF char_length(norm_code) NOT BETWEEN 3 AND 32 OR norm_code !~ '^[A-Z0-9_-]+$' THEN RETURN -2; END IF;
 END IF;
 PERFORM 1 FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 existing_order:=commerce.customer_order_request(subject,request_key);
 IF existing_order>0 THEN
  SELECT r.code INTO existing_code FROM promotions.order_redemptions r WHERE r.order_id=existing_order;
  IF existing_code IS DISTINCT FROM norm_code THEN RETURN -1; END IF;
 END IF;
 IF existing_order=0 AND handover_method='delivery' THEN
  fee:=geography.checkout_delivery_base_fee(service_area_id);
  -- A configured positive base fee needs a funding agreement and settlement.
  -- Until those are available, do not silently create a zero-fee order.
  IF jsonb_typeof(fee) IS DISTINCT FROM 'object' OR coalesce((fee->>'baseFeeMinor')::bigint,0)>0
  THEN RETURN -6; END IF;
 END IF;
 result:=commerce.create_order_with_pickup(subject,target_store,request_key,item_ids,quantities,
  handover_method,service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision);
 IF result>0 AND existing_order<=0 THEN
  PERFORM commerce.validate_public_discount(request_key,result,norm_code);
 END IF;
 IF result>0 AND existing_order<=0 AND norm_code IS NOT NULL THEN
  PERFORM commerce.apply_order_coupon(target_store,norm_code,result);
 END IF;
 IF result>0 AND existing_order<=0 AND handover_method='delivery' THEN
  policy:=merchants.checkout_delivery_thresholds(target_store);
  IF (policy->>'version')::bigint>0 THEN
   SELECT a.reviewed_body->'deliveryThresholdReview' INTO review FROM commerce.checkout_attempts a
   JOIN commerce.orders o ON o.customer_person_id=a.customer_person_id
   WHERE o.id=result AND a.request_id=request_key;
   IF review IS DISTINCT FROM jsonb_build_object('version',policy->'version','platformVersion',policy->'platformVersion')
    OR (policy->'minimumMinor') IS DISTINCT FROM (policy->'effectiveMinimumMinor')
    OR (policy->'freeThresholdMinor') IS DISTINCT FROM (policy->'effectiveFreeThresholdMinor')
   THEN RAISE EXCEPTION 'Delivery threshold requires review' USING ERRCODE='BT006'; END IF;
   SELECT o.currency,o.total_minor INTO order_currency,qualifying FROM commerce.orders o WHERE o.id=result;
   minimum:=(policy->>'effectiveMinimumMinor')::bigint;
   free:=(policy->>'effectiveFreeThresholdMinor')::bigint;
   IF ((minimum IS NOT NULL OR free IS NOT NULL) AND policy->>'currency' IS DISTINCT FROM order_currency)
    OR (minimum IS NOT NULL AND qualifying<minimum)
   THEN RAISE EXCEPTION 'Delivery threshold not satisfied' USING ERRCODE='BT006'; END IF;
   INSERT INTO commerce.order_delivery_threshold_evidence
    (order_id,store_id,store_version,platform_version,currency,qualifying_minor,minimum_minor,free_threshold_minor,free_threshold_met)
   VALUES(result,target_store,(policy->>'version')::bigint,(policy->>'platformVersion')::bigint,
    order_currency,qualifying,minimum,free,CASE WHEN free IS NOT NULL THEN qualifying>=free END);
  END IF;
 END IF;
 IF result>0 AND existing_order=0 AND handover_method='delivery' THEN
  INSERT INTO commerce.order_delivery_base_fees(order_id,service_area_id,base_fee_minor,currency,revision)
  VALUES(result,service_area_id,(fee->>'baseFeeMinor')::bigint,fee->>'currency',fee->>'revision');
 END IF;
 RETURN result;
EXCEPTION WHEN SQLSTATE 'BT006' THEN
 -- The exception rolls back order, inventory and coupon writes in this block.
 RETURN -6;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_coupon(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_coupon(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE existing bigint; result bigint; pickup jsonb; person bigint; mode text; automatic_code text;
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
  OR (existing=0 AND EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=result))
 THEN RAISE EXCEPTION 'Unsupported measured payment terms' USING ERRCODE='BM001'; END IF;
 IF existing=0 THEN
  SELECT a.reviewed_body#>>'{automaticDiscountReview,code}' INTO automatic_code
   FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND a.customer_person_id=person;
  PERFORM commerce.validate_public_discount(request_key,result,automatic_code);
  IF automatic_code IS NOT NULL THEN PERFORM commerce.apply_order_coupon(target_store,automatic_code,result); END IF;
 END IF;
 IF existing=0 AND pickup IS NOT NULL THEN
  INSERT INTO commerce.order_pickup_locations(order_id,location) VALUES(result,pickup);
 END IF;
 RETURN result;
EXCEPTION WHEN SQLSTATE 'BT006' THEN RETURN -6;
 WHEN SQLSTATE 'BM001' THEN RETURN -3;
 WHEN SQLSTATE 'BM002' THEN RETURN -1;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) RETURNS bigint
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
    -- Direct HTTP checkout may omit the separate save step. Persist automatic
    -- terms in this transaction so both order paths use the same review.
    IF reviewed ? 'automaticDiscountReview' THEN
      RETURN commerce.save_checkout_attempt(subject,request_key,reviewed);
    END IF;
    RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) TO scope_runtime;
