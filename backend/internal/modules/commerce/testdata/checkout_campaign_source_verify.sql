-- Uses the synthetic published Store and coupon from checkout_saleable_verify.
BEGIN;
INSERT INTO promotions.campaigns(id,store_id,coupon_id,title,starts_at,ends_at)
OVERRIDING SYSTEM VALUE VALUES
  (908001,902002,902002,'Synthetic source',clock_timestamp()-interval '1 hour',clock_timestamp()+interval '1 day');

SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE
  subject uuid := '00000000-0000-4000-8000-000000902001';
  request_key uuid := '00000000-0000-4000-8000-000000908002';
  reviewed jsonb := '{"storeId":902002,"campaignId":908001}';
BEGIN
  IF commerce.save_checkout_attempt(subject,'00000000-0000-4000-8000-000000908003',
      '{"storeId":902003,"campaignId":908001}') <> -1 THEN
    RAISE EXCEPTION 'Cross-Store campaign source accepted';
  END IF;
  IF commerce.save_checkout_attempt(subject,'00000000-0000-4000-8000-000000908004',
      '{"storeId":902002,"campaignId":"908001"}') <> -1 OR
     commerce.save_checkout_attempt(subject,'00000000-0000-4000-8000-000000908005',
      '{"storeId":902002,"campaignId":null}') <> -1 THEN
    RAISE EXCEPTION 'Malformed campaign source accepted';
  END IF;
  IF commerce.save_checkout_attempt(subject,request_key,reviewed) <> 1 THEN
    RAISE EXCEPTION 'Public campaign source rejected';
  END IF;
END;
$test$;
RESET ROLE;
UPDATE promotions.campaigns SET enabled=false WHERE id=908001;
SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE subject uuid := '00000000-0000-4000-8000-000000902001';
BEGIN
  IF commerce.save_checkout_attempt(subject,'00000000-0000-4000-8000-000000908006',
      '{"storeId":902002,"campaignId":908001}') <> -1 THEN
    RAISE EXCEPTION 'Withdrawn campaign source accepted';
  END IF;
  IF commerce.save_checkout_attempt(subject,'00000000-0000-4000-8000-000000908002',
      '{"storeId":902002,"campaignId":908001}') <> 1 THEN
    RAISE EXCEPTION 'Historical campaign source could not be replayed';
  END IF;
  IF commerce.close_checkout_attempt(subject,'00000000-0000-4000-8000-000000908002') <> 1 OR
     commerce.save_checkout_attempt(subject,'00000000-0000-4000-8000-000000908007',
      '{"storeId":902002}') <> 1 THEN
    RAISE EXCEPTION 'Ordinary checkout was blocked';
  END IF;
END;
$test$;
ROLLBACK;
