-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.validate_public_discount(request_key uuid, target_order bigint, supplied_code text) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE body jsonb; review jsonb; chosen jsonb; ord commerce.orders; coupon bigint; campaign bigint; at_time timestamptz; lines jsonb; expected jsonb; evaluation jsonb;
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
  IF EXISTS(SELECT FROM promotions.coupons WHERE id=coupon AND discount_type='buy_x_get_y') THEN
   lines:=promotions.order_quantity_lines(target_order);
   SELECT promotions.quantity_evaluation(k,ord.total_minor,ord.currency,clock_timestamp(),lines)
    INTO evaluation FROM promotions.coupons k WHERE k.id=coupon;
   IF evaluation->>'valid' IS DISTINCT FROM 'true'
    OR body->>'quantityDiscountFingerprint' IS DISTINCT FROM evaluation->>'quantityFingerprint'
   THEN RAISE EXCEPTION 'Quantity offer requires review' USING ERRCODE='40001'; END IF;
  ELSIF body ? 'quantityDiscountFingerprint' THEN
   RAISE EXCEPTION 'Quantity offer changed' USING ERRCODE='40001';
  END IF;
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
 lines:=promotions.order_quantity_lines(target_order);
 chosen:=promotions.best_quantity_public_discount(ord.store_id,ord.total_minor,ord.currency,at_time,ord.customer_person_id,lines);
 IF body->>'quantityDiscountFingerprint' IS DISTINCT FROM chosen->>'quantityFingerprint' THEN
  RAISE EXCEPTION 'Quantity offer changed' USING ERRCODE='40001'; END IF;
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
    IF reviewed ? 'automaticDiscountReview' OR reviewed ? 'quantityDiscountFingerprint' THEN
      RETURN commerce.save_checkout_attempt(subject,request_key,reviewed);
    END IF;
    RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
