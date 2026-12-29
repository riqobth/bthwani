-- Run after checkout_saleable_verify.sql. All changes roll back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE VALUES(902024,'Synthetic second item',902002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE VALUES(902025,902024,'Unit','04006381333948');
INSERT INTO catalog.store_skus(id,variant_id,store_id) VALUES('00000000-0000-4000-8000-000000902025',902025,902002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty) VALUES
 ('00000000-0000-4000-8000-000000902026','00000000-0000-4000-8000-000000902025','unit',100);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
 VALUES(902024,902002,'00000000-0000-4000-8000-000000902027','unit',200,'USD',
 '00000000-0000-4000-8000-000000902025','00000000-0000-4000-8000-000000902026');
UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
 WHERE root_stock_id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock SET available_qty=100 WHERE id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000902009' THEN 93 ELSE 7 END
 WHERE stock_id='00000000-0000-4000-8000-000000902006';
SET LOCAL session_replication_role=origin;
CREATE FUNCTION pg_temp.fail_item_adjustment() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 RAISE EXCEPTION 'Synthetic finance failure' USING ERRCODE='23514';
END;
$$;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 merchant uuid:='00000000-0000-4000-8000-000000902002';
 outsider uuid:='00000000-0000-4000-8000-000000902003';
 proposal uuid:='00000000-0000-4000-8000-000000902031';
 decision uuid:='00000000-0000-4000-8000-000000902032';
 reject_proposal uuid:='00000000-0000-4000-8000-000000902033';
 reject_decision uuid:='00000000-0000-4000-8000-000000902034';
 failure_proposal uuid:='00000000-0000-4000-8000-000000902035';
 failure_decision uuid:='00000000-0000-4000-8000-000000902036';
 n bigint; n2 bigint; n3 bigint; n4 bigint; n5 bigint; account_id bigint; v jsonb; stock_before integer;
 balance_before bigint; journal_before bigint; coupon_before bigint; held bigint; failed boolean;
BEGIN
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+2000 WHERE id=account_id;
 n:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000902030',
  ARRAY[902002::bigint,902024::bigint],ARRAY[2,1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF n<=0 THEN RAISE EXCEPTION 'Checkout failed: %',n; END IF;
 held:=finance.hold_order_payment_fenced(customer,n,'00000000-0000-4000-8000-000000902037',1,300,'USD');
 IF held<=0 OR commerce.transition_store_order(merchant,902002,n,1,'accept')<>2
 THEN RAISE EXCEPTION 'Accepted paid order setup failed: %',held; END IF;
 IF commerce.read_order_item_removal(customer,n,NULL) IS DISTINCT FROM 'null'::jsonb
  OR commerce.read_order_item_removal(outsider,n,NULL) IS DISTINCT FROM '404'::jsonb
  OR commerce.read_order_item_removal(merchant,n,NULL) IS DISTINCT FROM '404'::jsonb
  OR commerce.propose_order_item_removal(customer,902002,n,2,proposal,ARRAY[902024::bigint],'Unavailable') IS DISTINCT FROM '404'::jsonb
  OR commerce.propose_order_item_removal(merchant,999999,n,2,proposal,ARRAY[902024::bigint],'Unavailable') IS DISTINCT FROM '404'::jsonb
  OR commerce.propose_order_item_removal(merchant,902002,n,1,proposal,ARRAY[902024::bigint],'Unavailable') IS DISTINCT FROM '409'::jsonb
  OR commerce.propose_order_item_removal(merchant,902002,n,2,proposal,ARRAY[902002::bigint,902002::bigint],'Unavailable') IS DISTINCT FROM '400'::jsonb
  OR commerce.propose_order_item_removal(merchant,902002,n,2,proposal,ARRAY[902002::bigint,902024::bigint],'Unavailable') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Proposal scope, input or revision fence failed'; END IF;
 SELECT available_qty INTO stock_before FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902026';
 SELECT balance_minor INTO balance_before FROM finance.accounts WHERE id=account_id;
 SELECT count(*) INTO journal_before FROM finance.journal_entries;
 SELECT redeemed_count INTO coupon_before FROM promotions.coupons WHERE id=902002;
 v:=commerce.propose_order_item_removal(merchant,902002,n,2,proposal,ARRAY[902024::bigint],'Unavailable');
 IF v->>'state' IS DISTINCT FROM 'pending' OR (v->'quote'->>'currentTotalMinor')::bigint IS DISTINCT FROM 300::bigint
  OR (v->'quote'->>'newTotalMinor')::bigint IS DISTINCT FROM 100::bigint
  OR (v->'quote'->>'walletReleaseMinor')::bigint IS DISTINCT FROM 200::bigint
  OR commerce.propose_order_item_removal(merchant,902002,n,2,proposal,ARRAY[902024::bigint],'Unavailable') IS DISTINCT FROM v
  OR commerce.propose_order_item_removal(merchant,902002,n,2,proposal,ARRAY[902024::bigint],'Different') IS DISTINCT FROM '409'::jsonb
  OR commerce.propose_order_item_removal(merchant,902002,n,2,reject_proposal,ARRAY[902002::bigint],'Unavailable') IS DISTINCT FROM '409'::jsonb
  OR commerce.read_order_item_removal(customer,n,NULL) IS DISTINCT FROM v
  OR (SELECT balance_minor FROM finance.accounts WHERE id=account_id) IS DISTINCT FROM balance_before
  OR (SELECT count(*) FROM finance.journal_entries)<>journal_before
 THEN RAISE EXCEPTION 'Proposal or replay changed resources: %',v; END IF;
 IF commerce.decide_order_item_removal(merchant,n,proposal,2,decision,true) IS DISTINCT FROM '404'::jsonb
  OR commerce.decide_order_item_removal(outsider,n,proposal,2,decision,true) IS DISTINCT FROM '404'::jsonb
  OR commerce.decide_order_item_removal(customer,n,proposal,1,decision,true) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Payer or revision fence failed'; END IF;
 v:=commerce.decide_order_item_removal(customer,n,proposal,2,decision,true);
 IF v->>'state' IS DISTINCT FROM 'accepted' OR v->>'resultRevision' IS DISTINCT FROM '3'
  OR commerce.decide_order_item_removal(customer,n,proposal,2,decision,true) IS DISTINCT FROM v
  OR commerce.decide_order_item_removal(customer,n,proposal,2,decision,false) IS DISTINCT FROM '409'::jsonb
  OR commerce.decide_order_item_removal(customer,n,proposal,2,reject_decision,true) IS DISTINCT FROM '409'::jsonb
  OR (SELECT revision FROM commerce.orders WHERE id=n)<>3
  OR (SELECT total_minor FROM commerce.orders WHERE id=n)<>300
  OR (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=n)<>100
  OR (SELECT count(*) FROM commerce.effective_order_items WHERE order_id=n)<>1
  OR (SELECT state FROM inventory.reservations WHERE order_id=n AND stock_id='00000000-0000-4000-8000-000000902026') IS DISTINCT FROM 'removed'
  OR (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902026') IS DISTINCT FROM stock_before
  OR (SELECT balance_minor FROM finance.accounts WHERE id=account_id)<>balance_before+200
  OR (SELECT count(*) FROM finance.journal_entries)<>journal_before+1
  OR (SELECT redeemed_count FROM promotions.coupons WHERE id=902002)<>coupon_before
  OR NOT finance.order_item_adjustment_evidence(n) OR NOT promotions.order_item_adjustment_evidence(n)
 THEN RAISE EXCEPTION 'Accepted adjustment or replay failed: %',v; END IF;
 -- Rejecting a new proposal leaves order, stock, and money unchanged.
 v:=commerce.propose_order_item_removal(merchant,902002,n,3,reject_proposal,ARRAY[902002::bigint],'Unavailable');
 IF v IS DISTINCT FROM '409'::jsonb THEN RAISE EXCEPTION 'Last line removal must be denied: %',v; END IF;
 n2:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000902038',
  ARRAY[902002::bigint,902024::bigint],ARRAY[1,1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF n2<=0 OR finance.hold_order_payment_fenced(customer,n2,'00000000-0000-4000-8000-000000902039',1,300,'USD')<=0
  OR commerce.transition_store_order(merchant,902002,n2,1,'accept')<>2 THEN RAISE EXCEPTION 'Reject setup failed'; END IF;
 v:=commerce.propose_order_item_removal(merchant,902002,n2,2,reject_proposal,ARRAY[902024::bigint],'Unavailable');
 IF v->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Reject proposal failed: %',v; END IF;
 v:=commerce.decide_order_item_removal(customer,n2,reject_proposal,2,reject_decision,false);
 IF v->>'state' IS DISTINCT FROM 'rejected' OR v->>'resultRevision' IS DISTINCT FROM '2'
  OR commerce.decide_order_item_removal(customer,n2,reject_proposal,2,reject_decision,false) IS DISTINCT FROM v
  OR (SELECT count(*) FROM commerce.effective_order_items WHERE order_id=n2)<>2
  OR (SELECT count(*) FROM finance.order_item_adjustments WHERE order_id=n2)<>0
 THEN RAISE EXCEPTION 'Rejection or replay changed order: %',v; END IF;
 -- A changed revision makes a proposal stale and cannot authorize a debit.
 v:=commerce.propose_order_item_removal(merchant,902002,n2,2,failure_proposal,ARRAY[902024::bigint],'Unavailable');
 IF v->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Stale setup failed: %',v; END IF;
 IF commerce.transition_store_order(merchant,902002,n2,2,'mark_ready')<>3 THEN RAISE EXCEPTION 'Ready failed'; END IF;
 IF commerce.read_order_item_removal(customer,n2,NULL)->>'state' IS DISTINCT FROM 'stale'
  OR commerce.decide_order_item_removal(customer,n2,failure_proposal,2,failure_decision,true) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Stale proposal was accepted'; END IF;
 -- Invalid stock evidence is refused before writes. A later failure must
 -- also roll back the stock changes and all other effects of the decision.
 n3:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000902040',
  ARRAY[902002::bigint,902024::bigint],ARRAY[1,1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF n3<=0 OR finance.hold_order_payment_fenced(customer,n3,'00000000-0000-4000-8000-000000902041',1,300,'USD')<=0
  OR commerce.transition_store_order(merchant,902002,n3,1,'accept')<>2 THEN RAISE EXCEPTION 'Rollback setup failed'; END IF;
 v:=commerce.propose_order_item_removal(merchant,902002,n3,2,'00000000-0000-4000-8000-000000902042',
  ARRAY[902024::bigint],'Unavailable');
 IF v->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Rollback proposal failed: %',v; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE inventory.reservations SET state='released',resolved_at=clock_timestamp() WHERE order_id=n3 AND stock_id='00000000-0000-4000-8000-000000902026';
 PERFORM set_config('session_replication_role','origin',true);
 SELECT balance_minor INTO balance_before FROM finance.accounts WHERE id=account_id;
 SELECT count(*) INTO journal_before FROM finance.journal_entries;
 v:=commerce.decide_order_item_removal(customer,n3,'00000000-0000-4000-8000-000000902042',2,
   '00000000-0000-4000-8000-000000902043',true);
 IF v IS DISTINCT FROM '409'::jsonb OR (SELECT revision FROM commerce.orders WHERE id=n3)<>2
  OR EXISTS(SELECT FROM commerce.order_item_removal_decisions WHERE proposal_id='00000000-0000-4000-8000-000000902042')
  OR EXISTS(SELECT FROM finance.order_item_adjustments WHERE order_id=n3)
  OR (SELECT balance_minor FROM finance.accounts WHERE id=account_id)<>balance_before
  OR (SELECT count(*) FROM finance.journal_entries)<>journal_before
 THEN RAISE EXCEPTION 'Broken stock evidence was not refused'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE inventory.reservations SET state='held',resolved_at=NULL WHERE order_id=n3 AND stock_id='00000000-0000-4000-8000-000000902026';
 PERFORM set_config('session_replication_role','origin',true);
 CREATE TRIGGER synthetic_finance_failure BEFORE INSERT ON finance.order_item_adjustments
  FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_item_adjustment();
 failed:=false;
 BEGIN
  PERFORM commerce.decide_order_item_removal(customer,n3,'00000000-0000-4000-8000-000000902042',2,
   '00000000-0000-4000-8000-000000902043',true);
 EXCEPTION WHEN check_violation THEN failed:=true;
 END;
 DROP TRIGGER synthetic_finance_failure ON finance.order_item_adjustments;
 IF NOT failed OR (SELECT revision FROM commerce.orders WHERE id=n3)<>2
  OR EXISTS(SELECT FROM commerce.order_item_removal_decisions WHERE proposal_id='00000000-0000-4000-8000-000000902042')
  OR EXISTS(SELECT FROM finance.order_item_adjustments WHERE order_id=n3)
  OR EXISTS(SELECT FROM inventory.order_item_removal_adjustments WHERE order_id=n3)
  OR (SELECT state FROM inventory.reservations WHERE order_id=n3 AND stock_id='00000000-0000-4000-8000-000000902026') IS DISTINCT FROM 'held'
  OR (SELECT balance_minor FROM finance.accounts WHERE id=account_id)<>balance_before
  OR (SELECT count(*) FROM finance.journal_entries)<>journal_before
 THEN RAISE EXCEPTION 'Late finance failure did not roll back'; END IF;
 -- An active offer blocks changes. An assigned or authorized delivery can
 -- retain its binding while the payer consents, up to physical pickup.
 UPDATE merchants.store_availability SET delivery_enabled=true WHERE store_id=902002;
 n4:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000902044',
  ARRAY[902002::bigint,902024::bigint],ARRAY[1,1],'delivery',902002,'Address','Recipient','store',
  NULL,NULL,NULL,'wallet',false);
 IF n4<=0 THEN RAISE EXCEPTION 'Delivery checkout failed: %',n4; END IF;
 held:=finance.hold_order_payment_fenced(customer,n4,'00000000-0000-4000-8000-000000902045',1,300,'USD');
 IF held<=0 OR commerce.transition_store_order(merchant,902002,n4,1,'accept')<>2
 THEN RAISE EXCEPTION 'Delivery acceptance failed'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO fulfillment.captains(person_id,active) VALUES(902003,true);
 INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
 VALUES(n4,'offered',clock_timestamp()+interval '1 hour');
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.propose_order_item_removal(merchant,902002,n4,2,'00000000-0000-4000-8000-000000902046',
    ARRAY[902024::bigint],'Unavailable') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Live offer did not block proposal'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE fulfillment.deliveries SET stage='authorized',captain_id=902003,offer_expires_at=NULL WHERE order_id=n4;
 PERFORM set_config('session_replication_role','origin',true);
 v:=commerce.propose_order_item_removal(merchant,902002,n4,2,'00000000-0000-4000-8000-000000902046',
    ARRAY[902024::bigint],'Unavailable');
 IF v->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Authorized proposal failed: %',v; END IF;
 v:=commerce.decide_order_item_removal(customer,n4,'00000000-0000-4000-8000-000000902046',2,
   '00000000-0000-4000-8000-000000902047',true);
 IF v->>'state' IS DISTINCT FROM 'accepted'
  OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=n4 AND stage='authorized' AND captain_id=902003)
 THEN RAISE EXCEPTION 'Authorized delivery binding was not retained: %',v; END IF;
 n5:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000902048',
  ARRAY[902002::bigint,902024::bigint],ARRAY[1,1],'delivery',902002,'Address','Recipient','store',
  NULL,NULL,NULL,'wallet',false);
 IF n5<=0 THEN RAISE EXCEPTION 'Pickup fence checkout failed: %',n5; END IF;
 held:=finance.hold_order_payment_fenced(customer,n5,'00000000-0000-4000-8000-000000902049',1,300,'USD');
 IF held<=0 OR commerce.transition_store_order(merchant,902002,n5,1,'accept')<>2
 THEN RAISE EXCEPTION 'Pickup fence acceptance failed'; END IF;
 v:=commerce.propose_order_item_removal(merchant,902002,n5,2,'00000000-0000-4000-8000-000000902050',
    ARRAY[902024::bigint],'Unavailable');
 IF v->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Pickup fence proposal failed: %',v; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO fulfillment.captains(person_id,active) VALUES(902001,true);
 INSERT INTO fulfillment.deliveries(order_id,stage,captain_id,handoff_code) VALUES(n5,'picked_up',902001,'12345678');
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.decide_order_item_removal(customer,n5,'00000000-0000-4000-8000-000000902050',2,
    '00000000-0000-4000-8000-000000902051',true) IS DISTINCT FROM '409'::jsonb
  OR EXISTS(SELECT FROM commerce.order_item_removal_decisions WHERE proposal_id='00000000-0000-4000-8000-000000902050')
 THEN RAISE EXCEPTION 'Physical pickup allowed a late adjustment'; END IF;
END;
$test$;
ROLLBACK;
