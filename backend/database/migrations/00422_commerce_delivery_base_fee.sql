-- +goose Up
CREATE TABLE commerce.order_delivery_base_fees (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 service_area_id bigint NOT NULL REFERENCES geography.service_areas(id),
 base_fee_minor bigint CHECK(base_fee_minor=0),
 currency text CHECK(currency ~ '^[A-Z]{3}$'),
 revision text CHECK(revision ~ '^[1-9][0-9]*$'),
 CHECK((base_fee_minor IS NULL AND currency IS NULL AND revision IS NULL) OR
  (base_fee_minor IS NOT NULL AND currency IS NOT NULL AND revision IS NOT NULL))
);
-- +goose StatementBegin
CREATE FUNCTION commerce.preserve_delivery_base_fee() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Delivery base fee evidence is immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.preserve_delivery_base_fee() FROM PUBLIC;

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
