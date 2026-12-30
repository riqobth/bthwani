-- All changes are rolled back after verification.
BEGIN;
INSERT INTO identity.identity_links(provider_subject, person_id)
 VALUES('00000000-0000-4000-8000-000000902002', 902002);
INSERT INTO identity.store_access_grants(person_id, store_id)
 VALUES(902002, 902002);
INSERT INTO promotions.coupons(id, store_id, code, title, discount_type, discount_value, currency, min_subtotal_minor, max_redemptions, active, starts_at, expires_at)
 OVERRIDING SYSTEM VALUE
 VALUES(907001, 902002, 'BUDGET50', 'Budget cap coupon', 'fixed_minor', 50, 'YER', 0, 10, true, clock_timestamp() - interval '1 hour', clock_timestamp() + interval '7 days');
INSERT INTO promotions.coupons(id, store_id, code, title, discount_type, discount_value, currency, min_subtotal_minor, max_redemptions, active, starts_at, expires_at)
 OVERRIDING SYSTEM VALUE
 VALUES(907002, 902002, 'BUDGET60', 'Over cap coupon', 'fixed_minor', 60, 'YER', 0, 10, true, clock_timestamp() - interval '1 hour', clock_timestamp() + interval '7 days');

SET session_replication_role = replica;
INSERT INTO commerce.orders(id, request_id, customer_person_id, store_id, status, currency, total_minor)
 OVERRIDING SYSTEM VALUE
 VALUES
  (907101, '00000000-0000-4000-8000-000000907101', 900102, 902002, 'pending', 'YER', 400),
  (907102, '00000000-0000-4000-8000-000000907102', 900102, 902002, 'pending', 'YER', 400),
  (907103, '00000000-0000-4000-8000-000000907103', 900102, 902002, 'pending', 'YER', 400);
SET session_replication_role = origin;

DO $test$
DECLARE
 owner_sub uuid := '00000000-0000-4000-8000-000000902002';
 camp jsonb;
 camp_id bigint;
 camp_rev bigint;
 disc bigint;
 row_after promotions.campaigns;
 resumed jsonb;
 rejected_pair boolean := false;
 rejected_curr boolean := false;
 rejected_over boolean := false;
 rejected_resume boolean := false;
BEGIN
 -- Reject invalid budget pair
 BEGIN
  PERFORM promotions.create_campaign_with_budget(owner_sub, 902002, 907001, 'Bad pair', clock_timestamp() - interval '5 minutes', clock_timestamp() + interval '1 day', false, 100, NULL);
 EXCEPTION WHEN invalid_parameter_value THEN
  rejected_pair := true;
 END;
 IF NOT rejected_pair THEN RAISE EXCEPTION 'Mismatched budget pair was allowed'; END IF;

 -- Reject currency mismatch against fixed_minor coupon
 BEGIN
  PERFORM promotions.create_campaign_with_budget(owner_sub, 902002, 907001, 'Bad curr', clock_timestamp() - interval '5 minutes', clock_timestamp() + interval '1 day', false, 100, 'USD');
 EXCEPTION WHEN invalid_parameter_value THEN
  rejected_curr := true;
 END;
 IF NOT rejected_curr THEN RAISE EXCEPTION 'Mismatched budget currency was allowed'; END IF;

 -- Create campaign with total budget cap 100 YER
 camp := promotions.create_campaign_with_budget(owner_sub, 902002, 907001, 'Budget Cap 100', clock_timestamp() - interval '5 minutes', clock_timestamp() + interval '1 day', false, 100, 'YER');
 camp_id := (camp->>'id')::bigint;
 IF (camp->>'budgetCapMinor')::bigint <> 100 OR (camp->>'spentMinor')::bigint <> 0 OR camp->>'budgetCurrency' <> 'YER' THEN
  RAISE EXCEPTION 'Campaign creation mismatch: %', camp;
 END IF;

 -- Redeem order 1 (50 YER) -> spent=50, stays enabled
 disc := promotions.redeem_order_coupon(902002, 'BUDGET50', 907101);
 IF disc <> 50 THEN RAISE EXCEPTION 'Expected discount 50, got %', disc; END IF;
 SELECT * INTO row_after FROM promotions.campaigns WHERE id = camp_id;
 IF row_after.spent_minor <> 50 OR NOT row_after.enabled OR row_after.budget_exhausted_at IS NOT NULL THEN
  RAISE EXCEPTION 'Unexpected campaign state after first redemption: %', row_after;
 END IF;

 -- Point campaign temporarily to 60 YER coupon to test over-cap rejection (50 + 60 > 100)
 UPDATE promotions.campaigns SET coupon_id = 907002 WHERE id = camp_id;
 BEGIN
  PERFORM promotions.redeem_order_coupon(902002, 'BUDGET60', 907102);
 EXCEPTION WHEN serialization_failure THEN
  rejected_over := true;
 END;
 IF NOT rejected_over THEN RAISE EXCEPTION 'Over-budget redemption was allowed'; END IF;
 SELECT spent_minor INTO disc FROM promotions.campaigns WHERE id = camp_id;
 IF disc <> 50 THEN RAISE EXCEPTION 'Spent changed on rejected over-cap redemption: %', disc; END IF;
 UPDATE promotions.campaigns SET coupon_id = 907001 WHERE id = camp_id;

 -- Redeem order 3 (50 YER) -> hits exact cap 100, auto-pauses
 disc := promotions.redeem_order_coupon(902002, 'BUDGET50', 907103);
 IF disc <> 50 THEN RAISE EXCEPTION 'Expected discount 50 on cap order, got %', disc; END IF;
 SELECT * INTO row_after FROM promotions.campaigns WHERE id = camp_id;
 IF row_after.spent_minor <> 100 OR row_after.enabled OR row_after.budget_exhausted_at IS NULL THEN
  RAISE EXCEPTION 'Campaign did not auto-pause on budget exhaustion: %', row_after;
 END IF;
 IF EXISTS (SELECT FROM promotions.public_campaigns WHERE id = camp_id) THEN
  RAISE EXCEPTION 'Exhausted campaign remained visible in public_campaigns';
 END IF;

 -- Cannot manually re-enable while exhausted
 camp_rev := row_after.revision;
 BEGIN
  PERFORM promotions.update_store_campaign(owner_sub, 902002, camp_id, camp_rev, true, false);
 EXCEPTION WHEN serialization_failure THEN
  rejected_resume := true;
 END;
 IF NOT rejected_resume THEN RAISE EXCEPTION 'Exhausted campaign was manually re-enabled'; END IF;

 -- Release order 3 -> restores spent_minor to 50, does NOT auto-re-enable
 IF NOT promotions.release_order_coupon(907103) THEN
  RAISE EXCEPTION 'Expected release_order_coupon to succeed';
 END IF;
 SELECT * INTO row_after FROM promotions.campaigns WHERE id = camp_id;
 IF row_after.spent_minor <> 50 OR row_after.enabled THEN
  RAISE EXCEPTION 'Release did not restore spend cleanly or silently re-enabled: %', row_after;
 END IF;

 -- Explicit resume now succeeds and clears budget_exhausted_at
 resumed := promotions.update_store_campaign(owner_sub, 902002, camp_id, row_after.revision, true, false);
 IF (resumed->>'enabled')::boolean IS DISTINCT FROM true OR resumed ? 'budgetExhaustedAt' THEN
  RAISE EXCEPTION 'Explicit resume failed: %', resumed;
 END IF;

 -- A campaign's code cannot bypass its publication state through manual entry.
 PERFORM promotions.update_store_campaign(owner_sub,902002,camp_id,(resumed->>'revision')::bigint,false,false);
 resumed:=promotions.validate_store_coupon(902002,'BUDGET50',400,'YER');
 IF resumed->>'valid' IS DISTINCT FROM 'false' OR resumed->>'reason' IS DISTINCT FROM 'campaign_unavailable' THEN
  RAISE EXCEPTION 'Disabled campaign preview remained usable: %',resumed;
 END IF;
 rejected_resume:=false;
 BEGIN
  PERFORM promotions.redeem_order_coupon(902002,'BUDGET50',907102);
 EXCEPTION WHEN serialization_failure THEN rejected_resume:=true;
 END;
 IF NOT rejected_resume OR EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=907102) THEN
  RAISE EXCEPTION 'Disabled campaign code bypassed publication';
 END IF;
 UPDATE promotions.campaigns SET enabled=true,starts_at=clock_timestamp()-interval '2 days',
  ends_at=clock_timestamp()-interval '1 day' WHERE id=camp_id;
 rejected_resume:=false;
 BEGIN
  PERFORM promotions.redeem_order_coupon(902002,'BUDGET50',907102);
 EXCEPTION WHEN serialization_failure THEN rejected_resume:=true;
 END;
 IF NOT rejected_resume THEN RAISE EXCEPTION 'Expired campaign code was accepted'; END IF;
 UPDATE promotions.campaigns SET starts_at=clock_timestamp()+interval '1 day',
  ends_at=clock_timestamp()+interval '3 days' WHERE id=camp_id;
 SELECT * INTO row_after FROM promotions.campaigns WHERE id=camp_id;
 IF promotions.campaign_available(row_after,clock_timestamp()) IS DISTINCT FROM false
  OR promotions.campaign_available(row_after,clock_timestamp()+interval '2 days') IS DISTINCT FROM true
  OR EXISTS(SELECT FROM promotions.public_campaigns WHERE id=camp_id)
 THEN RAISE EXCEPTION 'Campaign time boundary was not evaluated at the requested time'; END IF;
 resumed:=promotions.validate_store_coupon(902002,'BUDGET60',400,'YER');
 IF resumed->>'valid' IS DISTINCT FROM 'true' OR promotions.redeem_order_coupon(902002,'BUDGET60',907102) IS DISTINCT FROM 60 THEN
  RAISE EXCEPTION 'Independent private coupon was affected: %',resumed;
 END IF;
END;
$test$;
ROLLBACK;
