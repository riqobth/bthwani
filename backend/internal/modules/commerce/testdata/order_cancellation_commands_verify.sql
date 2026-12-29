-- Run after checkout_saleable_verify.sql in the disposable verification database.
-- All mutations in this fixture roll back.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
INSERT INTO operators.operators(id,person_id,state) VALUES(902003,902003,'active');
-- Make the synthetic lots saleable without changing the stock quantities.
UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
 WHERE root_stock_id='00000000-0000-4000-8000-000000902006';
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 merchant uuid:='00000000-0000-4000-8000-000000902002';
 operator_id uuid:='00000000-0000-4000-8000-000000902003';
 p jsonb; p2 jsonb; preview jsonb; unconfigured bigint; pending bigint; accepted bigint;
 ready bigint; denied bigint; held_order bigint; custody_order bigint; review_order bigint;
 account_id bigint; held bigint; stock_before numeric; coupon_before bigint; journal_before bigint;
BEGIN
 unconfigured:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987201',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF unconfigured<=0 THEN RAISE EXCEPTION 'Unconfigured checkout failed: %',unconfigured; END IF;
 preview:=commerce.order_cancellation_preview(customer,unconfigured,NULL);
 IF preview->>'reason' IS DISTINCT FROM 'unconfigured'
  OR commerce.cancel_customer_order(customer,unconfigured,1)<>-1
 THEN RAISE EXCEPTION 'Unconfigured cancellation was allowed: %',preview; END IF;
 p:=commerce.publish_cancellation_policy(operator_id,'00000000-0000-4000-8000-000000987202',0,true,false,true,true);
 IF p->>'version' IS NULL THEN RAISE EXCEPTION 'Policy publication failed: %',p; END IF;
 IF commerce.order_cancellation_preview(customer,unconfigured,NULL)->>'reason' IS DISTINCT FROM 'unconfigured'
 THEN RAISE EXCEPTION 'Publication retroactively applied policy'; END IF;
 pending:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987203',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 accepted:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987204',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 ready:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987205',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF least(pending,accepted,ready)<=0 THEN RAISE EXCEPTION 'Phase checkout failed'; END IF;
 IF commerce.order_cancellation_preview(operator_id,pending,NULL)<>'404'::jsonb
  OR commerce.order_cancellation_preview(customer,pending,902002)<>'404'::jsonb
  OR commerce.cancel_customer_order(merchant,pending,1)<>0
  OR commerce.transition_store_order(customer,902002,pending,1,'reject')<>0
  OR commerce.cancel_customer_order(customer,pending,2)<>-1
 THEN RAISE EXCEPTION 'Authorization or revision check failed'; END IF;
 -- Subsequent policy changes do not affect the three captured orders.
 p2:=commerce.publish_cancellation_policy(operator_id,'00000000-0000-4000-8000-000000987206',
  (p->>'version')::bigint,false,true,false,false);
 IF p2->>'version' IS NULL OR (SELECT policy_version FROM commerce.order_cancellation_snapshots WHERE order_id=pending)
   IS DISTINCT FROM (p->>'version')::bigint
 THEN RAISE EXCEPTION 'Policy snapshot changed'; END IF;
 denied:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987207',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF denied<=0 OR commerce.order_cancellation_preview(customer,denied,NULL)->>'reason' IS DISTINCT FROM 'policy'
  OR commerce.cancel_customer_order(customer,denied,1)<>-1
  OR commerce.transition_store_order(merchant,902002,denied,1,'reject')<>-1
 THEN RAISE EXCEPTION 'New policy did not deny pending cancellation'; END IF;
 IF commerce.transition_store_order(merchant,902002,accepted,1,'accept')<>2
  OR commerce.order_cancellation_preview(customer,accepted,NULL)->>'reason' IS DISTINCT FROM 'policy'
  OR commerce.cancel_customer_order(customer,accepted,2)<>-1
  OR commerce.transition_store_order(merchant,902002,accepted,2,'reject')<>-1
  OR commerce.transition_store_order(merchant,902002,ready,1,'accept')<>2
  OR commerce.transition_store_order(merchant,902002,ready,2,'mark_ready')<>3
  OR commerce.order_cancellation_preview(customer,ready,NULL)->>'reason' IS DISTINCT FROM 'allowed'
  OR commerce.cancel_customer_order(customer,ready,3)<>4
  OR commerce.cancel_customer_order(customer,ready,3)<>4
  OR commerce.cancel_customer_order(customer,ready,2)<>-1
 THEN RAISE EXCEPTION 'Phase rules or cancellation replay failed'; END IF;
 IF commerce.transition_store_order(merchant,902002,pending,1,'reject')<>2
  OR commerce.transition_store_order(merchant,902002,pending,1,'reject')<>2
  OR commerce.cancel_customer_order(customer,pending,1)<>-1
 THEN RAISE EXCEPTION 'Merchant rejection or replay failed'; END IF;
 IF (SELECT status FROM commerce.orders WHERE id=pending) IS DISTINCT FROM 'rejected'
 THEN RAISE EXCEPTION 'Merchant rejection was not persisted'; END IF;
 -- A new order captures p2, which permits customer cancellation only once accepted.
 IF commerce.transition_store_order(merchant,902002,denied,1,'accept')<>2
  OR commerce.order_cancellation_preview(customer,denied,NULL)->>'reason' IS DISTINCT FROM 'allowed'
  OR commerce.cancel_customer_order(customer,denied,2)<>3
 THEN RAISE EXCEPTION 'Accepted cancellation under new policy failed'; END IF;
 -- A live offer prevents release. Expiration permits withdrawal and cancellation.
 custody_order:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987208',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF custody_order<=0 OR commerce.transition_store_order(merchant,902002,custody_order,1,'accept')<>2
 THEN RAISE EXCEPTION 'Custody setup failed'; END IF;
 INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
 VALUES(custody_order,'offered',clock_timestamp()+interval '1 hour');
 IF commerce.order_cancellation_preview(customer,custody_order,NULL)->>'reason' IS DISTINCT FROM 'custody'
  OR commerce.cancel_customer_order(customer,custody_order,2)<>-1
 THEN RAISE EXCEPTION 'Active offer allowed cancellation'; END IF;
 -- A committed Captain is a separate custody state, even without a live offer.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE fulfillment.deliveries SET stage='assigned',captain_id=902003,offer_expires_at=NULL WHERE order_id=custody_order;
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.order_cancellation_preview(customer,custody_order,NULL)->>'reason' IS DISTINCT FROM 'custody'
  OR commerce.cancel_customer_order(customer,custody_order,2)<>-1
 THEN RAISE EXCEPTION 'Committed Captain allowed cancellation'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE fulfillment.deliveries SET stage='offered',captain_id=NULL,offer_expires_at=clock_timestamp()-interval '1 second'
  WHERE order_id=custody_order;
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.cancel_customer_order(customer,custody_order,2)<>3
 THEN RAISE EXCEPTION 'Expired offer was not withdrawn'; END IF;
 IF (SELECT stage FROM fulfillment.deliveries WHERE order_id=custody_order) IS DISTINCT FROM 'withdrawn'
 THEN RAISE EXCEPTION 'Expired offer withdrawal was not persisted'; END IF;
 -- Fund a nonzero order under p2 and cancel after acceptance.
 held_order:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987209',
  ARRAY[902002::bigint],ARRAY[2],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF held_order<=0 THEN RAISE EXCEPTION 'Held checkout failed: %',held_order; END IF;
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=account_id;
 held:=finance.hold_order_payment_fenced(customer,held_order,'00000000-0000-4000-8000-000000987210',1,100,'USD');
 IF held<=0 OR commerce.transition_store_order(merchant,902002,held_order,1,'accept')<>2
 THEN RAISE EXCEPTION 'Held order acceptance failed: %',held; END IF;
 SELECT available_qty INTO stock_before FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006';
 SELECT redeemed_count INTO coupon_before FROM promotions.coupons WHERE id=902002;
 SELECT count(*) INTO journal_before FROM finance.journal_entries;
 preview:=commerce.order_cancellation_preview(customer,held_order,NULL);
 IF preview->>'effect' IS DISTINCT FROM 'release_hold'
  OR commerce.cancel_customer_order(customer,held_order,2)<>3
  OR commerce.cancel_customer_order(customer,held_order,2)<>3
 THEN RAISE EXCEPTION 'Held cancellation or replay failed: %',preview; END IF;
 IF (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006') IS DISTINCT FROM stock_before+2
  OR (SELECT redeemed_count FROM promotions.coupons WHERE id=902002) IS DISTINCT FROM coupon_before-1
  OR (SELECT count(*) FROM finance.journal_entries)<>journal_before+1
  OR (SELECT balance_minor FROM finance.accounts WHERE id=account_id)<>1000
  OR (SELECT financial_effect FROM commerce.order_cancellation_decisions WHERE order_id=held_order) IS DISTINCT FROM 'released'
 THEN RAISE EXCEPTION 'Held cancellation, stock/coupon or financial replay failed: %',preview; END IF;
 -- Broken payment evidence must require review and leave all resources untouched.
 review_order:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987211',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF review_order<=0 THEN RAISE EXCEPTION 'Review setup failed'; END IF;
 held:=finance.hold_order_payment_fenced(customer,review_order,'00000000-0000-4000-8000-000000987212',1,100,'USD');
 IF held<=0 OR commerce.transition_store_order(merchant,902002,review_order,1,'accept')<>2
 THEN RAISE EXCEPTION 'Review hold setup failed'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE finance.order_payment_attempts SET amount_minor=amount_minor+1 WHERE order_id=review_order;
 PERFORM set_config('session_replication_role','origin',true);
 SELECT available_qty INTO stock_before FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006';
 SELECT count(*) INTO journal_before FROM finance.journal_entries;
 IF commerce.order_cancellation_preview(customer,review_order,NULL)->>'reason' IS DISTINCT FROM 'financial_review'
  OR commerce.cancel_customer_order(customer,review_order,2)<>-1
  OR (SELECT status FROM commerce.orders WHERE id=review_order) IS DISTINCT FROM 'accepted'
  OR (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006') IS DISTINCT FROM stock_before
  OR (SELECT count(*) FROM finance.journal_entries)<>journal_before
 THEN RAISE EXCEPTION 'Financial review did not block cancellation'; END IF;
END;
$test$;
ROLLBACK;
