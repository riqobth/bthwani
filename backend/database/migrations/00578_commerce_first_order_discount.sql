-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.validate_public_discount(request_key uuid, target_order bigint, supplied_code text) RETURNS void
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
 chosen:=promotions.best_customer_public_discount(ord.store_id,ord.total_minor,ord.currency,at_time,ord.customer_person_id);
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
