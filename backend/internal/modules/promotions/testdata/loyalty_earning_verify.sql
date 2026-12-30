BEGIN;
-- Disposable isolated database only. Seed unrelated identity/store dependencies
-- without constructing the entire product journey. Refunds run with triggers enabled.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (900101),(900102),(900103);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000000101',900101),
       ('00000000-0000-4000-8000-000000000102',900102);
INSERT INTO operators.operators(id,person_id,state) VALUES (900101,900101,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES (900101);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (900103,900103,'active');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (900104,900103);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
SELECT n,('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,900102,900104,'completed','USD',400
FROM generate_series(900101,900104) n;
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
SELECT n,n,'Synthetic item','unit',100,4,400,
 '00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000022'
FROM generate_series(900101,900104) n;
INSERT INTO commerce.after_delivery_reviews(order_id,reason)
SELECT n,'damaged_item' FROM generate_series(900101,900104) n;
INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_at,received_by,condition,inspected_at,inspected_by)
SELECT n,n,CASE WHEN n IN (900102,900104) THEN 4 ELSE 2 END,'2026-01-01 00:00Z',900101,
 'apparently_intact','2026-01-02 00:00Z',900101 FROM generate_series(900101,900104) n;
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES ('00000000-0000-4000-8000-000000000100',900104,'USD',1250,'order_total','platform','wallet','truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
VALUES ('00000000-0000-4000-8000-000000000100',900104,'USD',tstzrange('2020-01-01','2100-01-01','[)'),900101,
 '00000000-0000-4000-8000-000000000100');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
SELECT n,1250,'preview_agreement','00000000-0000-4000-8000-000000000100' FROM generate_series(900101,900104) n;
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor) VALUES
 (900101,'customer',900102,'available','USD',0),
 (900102,'merchant',900103,'available','USD',1400),
 (900103,'platform',0,'escrow','USD',0),
 (900104,'platform',0,'revenue','USD',200);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor,settled_commission_bps)
SELECT n*10+1,'order_hold:'||n,'order_hold',n,'USD',400,NULL FROM generate_series(900101,900104) n
UNION ALL
SELECT n*10+2,'order_settle:'||n,'order_settle',n,'USD',400,1250 FROM generate_series(900101,900104) n;
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
SELECT n*10+1,900101,-400 FROM generate_series(900101,900104) n UNION ALL
SELECT n*10+1,900103,400 FROM generate_series(900101,900104) n UNION ALL
SELECT n*10+2,900103,-400 FROM generate_series(900101,900104) n UNION ALL
SELECT n*10+2,900102,350 FROM generate_series(900101,900104) n UNION ALL
SELECT n*10+2,900104,50 FROM generate_series(900101,900104) n;
INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
VALUES ('00000000-0000-4000-8000-000000000301',900104,900102,1,400,'USD',9001041);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES (900105,'00000000-0000-4000-8000-000000000105',900102,900104,'cancelled','USD',400);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor)
VALUES (9001051,'order_hold:900105','order_hold',900105,'USD',400),
       (9001052,'order_release:900105','order_release',900105,'USD',400);
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001051,900101,-400),(9001051,900103,400),(9001052,900101,400),(9001052,900103,-400);
INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
VALUES ('00000000-0000-4000-8000-000000000305',900105,900102,1,400,'USD',9001051);
-- Cash settlement fixture has no wallet payment attempt.
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES (900106,'00000000-0000-4000-8000-000000000106',900102,900104,'completed','USD',400);
INSERT INTO finance.order_tenders(order_id,mode) VALUES (900106,'cash');
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES ('00000000-0000-4000-8000-000000000106',900104,'USD',1250,'order_total','platform','cash','truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
VALUES (900106,1250,'preview_agreement','00000000-0000-4000-8000-000000000106');
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor)
VALUES (900105,'platform',0,'clearing','USD',0);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor,settled_commission_bps)
VALUES (9001061,'synthetic-cod-collect','cod_collect',900106,'USD',400,NULL),
       (9001062,'synthetic-cod-handover','cod_handover',900106,'USD',400,NULL),
       (9001063,'order_settle:900106','order_settle',900106,'USD',400,1250);
INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,
 collect_request_id,collect_entry_id,handover_request_id,handover_entry_id,handed_over_by,handed_over_at)
VALUES (900106,900107,900104,'USD',400,'handed_over','00000000-0000-4000-8000-000000000306',9001061,
 '00000000-0000-4000-8000-000000000307',9001062,900101,clock_timestamp());
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001063,900105,-400),(9001063,900102,350),(9001063,900104,50);
-- Mixed settlement preserves the wallet hold and separately collected cash.
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
 handover_method,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
VALUES (900108,'00000000-0000-4000-8000-000000000108',900102,900109,'completed','USD',400,
 'delivery',900109,'City','Area','Address','Recipient','bthwani');
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES ('00000000-0000-4000-8000-000000000109',900109,'USD',1250,'order_total','platform','mixed','truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
VALUES (900108,1250,'preview_agreement','00000000-0000-4000-8000-000000000109');
INSERT INTO finance.order_tenders(order_id,mode) VALUES (900108,'mixed');
INSERT INTO finance.order_tender_splits(order_id,wallet_minor,cash_minor,currency) VALUES (900108,250,150,'USD');
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor)
VALUES (900107,'captain',900107,'earned','USD',0);
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor)
VALUES (900108,'captain',900107,'escrow','USD',0);
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001061,900105,-400),(9001061,900108,400),(9001062,900108,-400),(9001062,900105,400);
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor,settled_commission_bps)
VALUES (9001081,'order_hold:900108','order_hold',900108,'USD',250,NULL),
       (9001082,'synthetic-mixed-collect','cod_collect',900108,'USD',150,NULL),
       (9001083,'order_settle:900108','order_settle',900108,'USD',400,1250);
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001081,900101,-250),(9001081,900103,250),(9001082,900105,150),(9001082,900107,-150),
       (9001083,900103,-250),(9001083,900105,-150),(9001083,900102,350),(9001083,900104,50);
INSERT INTO finance.cod_custody(order_id,captain_person_id,store_id,currency,amount_minor,status,collect_request_id,collect_entry_id)
VALUES (900108,900107,900109,'USD',150,'collected','00000000-0000-4000-8000-000000000308',9001082);
INSERT INTO finance.cod_reservations(order_id,assignment_revision,captain_person_id,account_id,currency,amount_minor,state)
VALUES (900108,1,900107,900107,'USD',150,'collected');
INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
VALUES ('00000000-0000-4000-8000-000000000308',900108,900102,1,400,'USD',9001081);
-- Replica mode bypasses the order insert trigger; retain the original beneficiary explicitly.
INSERT INTO finance.order_beneficiaries(order_id,merchant_id)
SELECT id,900103 FROM commerce.orders WHERE id BETWEEN 900101 AND 900108;

INSERT INTO merchants.stores(id,name) VALUES (900104,'Synthetic store');
DELETE FROM finance.postings WHERE entry_id=9001032;
DELETE FROM finance.journal_entries WHERE id=9001032;
UPDATE finance.accounts SET balance_minor=400 WHERE id=900103;
UPDATE commerce.orders SET status='ready' WHERE id IN (900103,900104);
INSERT INTO merchants.stores(id,name) VALUES (900109,'Synthetic mixed store');
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
 SELECT n,n,'Synthetic item','unit',100,4,400,gen_random_uuid(),gen_random_uuid() FROM unnest(ARRAY[900106,900108]) n;
-- Fee-bearing whole-order case. Finance does not yet expose a fee-bearing
-- refund command, so its eventual verified receipt is simulated below.
UPDATE commerce.orders SET total_minor=450 WHERE id=900102;
UPDATE finance.journal_entries SET amount_minor=450 WHERE id IN (9001021,9001022);
UPDATE finance.postings SET amount_minor=CASE
 WHEN entry_id=9001021 AND account_id=900101 THEN -450
 WHEN entry_id=9001021 AND account_id=900103 THEN 450
 WHEN entry_id=9001022 AND account_id=900103 THEN -450
 WHEN entry_id=9001022 AND account_id=900102 THEN 394
 WHEN entry_id=9001022 AND account_id=900104 THEN 56 ELSE amount_minor END
 WHERE entry_id IN (9001021,9001022);
UPDATE finance.accounts SET balance_minor=1444 WHERE id=900102;
UPDATE finance.accounts SET balance_minor=206 WHERE id=900104;
-- Bind the full-refund fixture to a received delivery for rating continuity.
INSERT INTO identity.people(id) VALUES(900107);
INSERT INTO fulfillment.captains(person_id,active) VALUES(900107,true);
INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) VALUES(900109,'YE','City',true,1,900101);
INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) VALUES(900109,900109,'Area',true,1,900101);
UPDATE commerce.orders SET handover_method='delivery',delivery_source='bthwani',delivery_service_area_id=900109,
 delivery_city_name='City',delivery_service_area_name='Area',delivery_address='Address',recipient_name='Recipient'
 WHERE id=900104;
INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(900104,900107,'delivered');
INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES(900104,1,900102,'receive');
SET session_replication_role=origin;

INSERT INTO promotions.loyalty_program_revisions
 (program_scope,store_id,revision,active,currency,points_per_unit,eligible_minor_per_unit,funding_party,eligible_store_ids,request_id,actor_person_id)
 VALUES ('store',900104,1,true,'USD',2,100,'store',ARRAY[900104]::bigint[],gen_random_uuid(),900101);
INSERT INTO promotions.loyalty_program_revisions
 (program_scope,store_id,revision,active,currency,points_per_unit,eligible_minor_per_unit,funding_party,eligible_store_ids,request_id,actor_person_id)
 VALUES ('store',900109,1,true,'USD',2,100,'store',ARRAY[900109]::bigint[],gen_random_uuid(),900101);
DO $$
DECLARE settled bigint; version text; receipt jsonb; replay jsonb; request uuid; balance bigint;
 subject uuid:='00000000-0000-4000-8000-000000000101';
BEGIN
 IF NOT finance.has_verified_order_payment(900101) THEN RAISE EXCEPTION 'seed payment not verified'; END IF;
 PERFORM promotions.capture_completed_loyalty(900101);
 IF NOT EXISTS(SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=900101 AND outcome='earned' AND points=8)
 THEN RAISE EXCEPTION 'verified completed failed'; END IF;
 UPDATE commerce.orders SET status='completed' WHERE id=900103;
 IF NOT EXISTS(SELECT FROM promotions.completed_loyalty_terms WHERE order_id=900103)
 OR EXISTS(SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=900103)
 THEN RAISE EXCEPTION 'unsettled order earned'; END IF;
 INSERT INTO promotions.loyalty_program_revisions
  (program_scope,store_id,revision,active,currency,points_per_unit,eligible_minor_per_unit,funding_party,eligible_store_ids,request_id,actor_person_id)
  VALUES ('store',900104,2,false,'USD',9,100,'store',ARRAY[900104]::bigint[],gen_random_uuid(),900101);
 settled:=finance.settle_completed_order('00000000-0000-4000-8000-000000000101',900104,900103,1250);
 IF settled<=0 OR NOT finance.has_verified_order_payment(900103)
 THEN RAISE EXCEPTION 'settlement failed %',settled; END IF;
 IF NOT EXISTS(SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=900103 AND outcome='earned' AND points=8)
 THEN RAISE EXCEPTION 'completion then settlement failed'; END IF;
 INSERT INTO promotions.loyalty_program_revisions
  (program_scope,store_id,revision,active,currency,points_per_unit,eligible_minor_per_unit,funding_party,eligible_store_ids,request_id,actor_person_id)
  VALUES ('store',900104,3,true,'USD',2,100,'store',ARRAY[900104]::bigint[],gen_random_uuid(),900101);
 IF NOT finance.has_verified_order_payment(900104) THEN RAISE EXCEPTION 'paid-first seed invalid'; END IF;
 UPDATE commerce.orders SET status='completed' WHERE id=900104;
 IF NOT EXISTS(SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=900104 AND outcome='earned' AND points=8)
 THEN RAISE EXCEPTION 'settlement then completion failed'; END IF;
 INSERT INTO promotions.loyalty_program_revisions
  (program_scope,store_id,revision,active,currency,points_per_unit,eligible_minor_per_unit,funding_party,eligible_store_ids,request_id,actor_person_id)
  VALUES ('platform',NULL,1,true,'USD',1,100,'platform',ARRAY[900104]::bigint[],gen_random_uuid(),900101);
 PERFORM promotions.capture_completed_loyalty(900106);
 IF NOT EXISTS (SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=900106 AND outcome='overlap_review')
 OR NOT EXISTS (SELECT FROM promotions.loyalty_review_queue WHERE order_id=900106 AND reason='overlap_review')
 THEN RAISE EXCEPTION 'overlap must require review'; END IF;
 INSERT INTO promotions.loyalty_program_revisions
  (program_scope,store_id,revision,active,currency,points_per_unit,eligible_minor_per_unit,funding_party,eligible_store_ids,request_id,actor_person_id)
  VALUES ('platform',NULL,2,false,'USD',1,100,'platform',ARRAY[900104]::bigint[],gen_random_uuid(),900101);
 PERFORM promotions.capture_completed_loyalty(900108);
 IF NOT EXISTS(SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=900108 AND outcome='earned' AND points=8)
 THEN RAISE EXCEPTION 'cash or mixed verified payment failed'; END IF;
 PERFORM promotions.capture_completed_loyalty(900103);
 PERFORM promotions.capture_completed_loyalty(900104);
 IF (SELECT count(*) FROM promotions.loyalty_entries WHERE order_id IN (900101,900103,900104) AND entry_kind='earn')<>3
 THEN RAISE EXCEPTION 'duplicate grant'; END IF;
 -- Simulate already-spent points through the private ledger primitive in this fixture.
 PERFORM promotions.capture_completed_loyalty(900102);
 SELECT points_balance INTO balance FROM promotions.loyalty_accounts
  WHERE program_scope='store' AND store_id=900104 AND person_id=900102;
 PERFORM promotions.apply_loyalty_redemption(gen_random_uuid(),'store',900104,900102,balance-1,'store',NULL);
 version:=finance.return_evidence_version(finance.return_evidence_snapshot(900101,900101));
 receipt:=finance.attest_return_coupon_evidence(subject,900101,900101,version,false);
 IF receipt->>'state' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'attestation failed %',receipt; END IF;
 version:=finance.read_partial_inspected_wallet_refund(subject,900101,900101)->>'evidenceVersion';
 request:=gen_random_uuid();
 receipt:=finance.refund_partial_inspected_wallet_order(subject,900101,900101,request,version,'partial_return_verified');
 replay:=finance.refund_partial_inspected_wallet_order(subject,900101,900101,request,version,'partial_return_verified');
 IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' OR receipt IS DISTINCT FROM replay
 OR NOT EXISTS(SELECT FROM promotions.loyalty_refund_adjustments WHERE order_id=900101
   AND requested_points=4 AND deducted_points=1 AND shortfall_points=3 AND outcome='shortfall_review')
 OR (SELECT points_balance FROM promotions.loyalty_accounts WHERE program_scope='store'
   AND store_id=900104 AND person_id=900102)<>0
 THEN RAISE EXCEPTION 'partial refund shortfall or replay failed %',receipt; END IF;
 receipt:=discovery.order_delivery_rating('00000000-0000-4000-8000-000000000102',900104,4,NULL);
 IF receipt->>'score' IS DISTINCT FROM '4' THEN RAISE EXCEPTION 'Delivery rating before refund failed %',receipt; END IF;
 version:=finance.return_evidence_version(finance.return_evidence_snapshot(900104,900104));
 receipt:=finance.attest_return_coupon_evidence(subject,900104,900104,version,false);
 IF receipt->>'state' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'full attestation failed %',receipt; END IF;
 version:=finance.read_inspected_wallet_refund(subject,900104,900104)->>'evidenceVersion';
 request:=gen_random_uuid();
 receipt:=finance.refund_inspected_wallet_order(subject,900104,900104,request,version,'full_return_verified');
 replay:=finance.refund_inspected_wallet_order(subject,900104,900104,request,version,'full_return_verified');
 IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' OR receipt IS DISTINCT FROM replay
 OR NOT EXISTS(SELECT FROM promotions.loyalty_refund_adjustments WHERE order_id=900104
  AND requested_points=8 AND deducted_points=0 AND shortfall_points=8 AND outcome='shortfall_review')
 OR (SELECT count(*) FROM promotions.loyalty_review_queue WHERE order_id IN (900101,900104)
     AND reason='shortfall_review')<>2
 THEN RAISE EXCEPTION 'full refund shortfall or replay failed %',receipt; END IF;
 receipt:=discovery.order_delivery_rating('00000000-0000-4000-8000-000000000102',900104,NULL,NULL);
 IF receipt->>'score' IS DISTINCT FROM '4' OR receipt->>'revision' IS DISTINCT FROM '1'
 THEN RAISE EXCEPTION 'Delivery rating lost after full refund %',receipt; END IF;

 -- Simulate a verified full refund receipt for a fee-bearing order. The
 -- current Finance command rejects fee-bearing orders, so this exercises the
 -- loyalty receipt handler independently of a future Finance capability.
 settled:=finance.next_entry('synthetic-fee-refund','order_refund',900102,'USD',450);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor)
 VALUES(settled,900101,450),(settled,900102,-394),(settled,900104,-56);
 UPDATE finance.accounts SET balance_minor=balance_minor+450 WHERE id=900101;
 UPDATE finance.accounts SET balance_minor=balance_minor-394 WHERE id=900102;
 UPDATE finance.accounts SET balance_minor=balance_minor-56 WHERE id=900104;
 INSERT INTO finance.inspected_wallet_refunds(order_id,item_id,request_id,evidence_version,reason,approved_by,
  hold_entry_id,settlement_entry_id,refund_entry_id,currency,amount_minor,merchant_minor,platform_minor)
 VALUES(900102,900102,gen_random_uuid(),repeat('a',64),'full_return_verified',900101,
  9001021,9001022,settled,'USD',450,394,56);
 IF NOT EXISTS (SELECT FROM promotions.loyalty_refund_adjustments WHERE order_id=900102
   AND requested_points=8 AND deducted_points=0 AND shortfall_points=8 AND outcome='shortfall_review')
 THEN RAISE EXCEPTION 'fee-bearing full refund did not reverse goods-only award'; END IF;
 IF has_function_privilege('scope_runtime','promotions.redeem_loyalty_points(uuid,uuid,text,bigint,bigint,bigint,text,bigint)','EXECUTE')
 THEN RAISE EXCEPTION 'arbitrary redemption remains callable'; END IF;
END $$;

-- Review pages expose only authorized summaries and retain stable order cursors.
DO $test$
DECLARE page jsonb; next_page jsonb; cursor_id bigint;
 operator_subject uuid:='00000000-0000-4000-8000-000000000101';
 customer_subject uuid:='00000000-0000-4000-8000-000000000102';
BEGIN
 BEGIN
  PERFORM promotions.read_loyalty_review_page(customer_subject,NULL);
  RAISE EXCEPTION 'Customer could read loyalty reviews';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM promotions.read_loyalty_review_page(operator_subject,0);
  RAISE EXCEPTION 'Invalid review cursor accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 page:=promotions.read_loyalty_review_page(operator_subject,NULL);
 IF NOT jsonb_path_exists(page,'$.items[*] ? (@.reasons[*] == "overlap_review")')
  OR NOT jsonb_path_exists(page,'$.items[*] ? (@.shortfallPoints > 0)')
  OR jsonb_path_exists(page,'$.items[*].payerPersonId')
 THEN RAISE EXCEPTION 'Review summary failed: %',page; END IF;
END;
$test$;

SET LOCAL session_replication_role=replica;
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 SELECT n,gen_random_uuid(),900102,900104,'completed','USD',400 FROM generate_series(900200,900300) n;
INSERT INTO promotions.completed_loyalty_terms
 (order_id,payer_person_id,store_id,currency,goods_subtotal_minor,discount_minor,total_minor,candidate_revision_ids)
 SELECT n,900102,900104,'USD',400,0,400,ARRAY[]::bigint[] FROM generate_series(900200,900300) n;
INSERT INTO promotions.completed_loyalty_earnings(order_id,outcome,points)
 SELECT n,'overlap_review',0 FROM generate_series(900200,900300) n;
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE page jsonb; next_page jsonb; cursor_id bigint;
BEGIN
 page:=promotions.read_loyalty_review_page('00000000-0000-4000-8000-000000000101',NULL);
 cursor_id:=(page->>'nextBeforeOrderId')::bigint;
 IF jsonb_array_length(page->'items') IS DISTINCT FROM 100 OR cursor_id IS DISTINCT FROM 900201
 THEN RAISE EXCEPTION 'First review page failed: %',page; END IF;
 next_page:=promotions.read_loyalty_review_page('00000000-0000-4000-8000-000000000101',cursor_id);
 IF (next_page->'items'->0->>'orderId')::bigint IS DISTINCT FROM 900200
  OR next_page->>'nextBeforeOrderId' IS NOT NULL
 THEN RAISE EXCEPTION 'Second review page failed: %',next_page; END IF;
END;
$test$;

SET LOCAL session_replication_role=replica;
INSERT INTO merchants.stores(id,name)
 SELECT n,'Synthetic loyalty store' FROM generate_series(901000,901100) n;
INSERT INTO promotions.loyalty_accounts(program_scope,store_id,person_id,points_balance)
 SELECT 'store',n,900102,1 FROM generate_series(901000,901100) n;
INSERT INTO promotions.loyalty_accounts(program_scope,store_id,person_id,points_balance)
 VALUES ('store',901000,900101,10);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE page jsonb; cursor_id bigint;
 customer_subject uuid:='00000000-0000-4000-8000-000000000102';
BEGIN
 page:=promotions.read_my_loyalty_accounts(customer_subject,NULL);
 cursor_id:=(page->>'nextBeforeId')::bigint;
 IF jsonb_array_length(page->'accounts') IS DISTINCT FROM 100 OR cursor_id IS NULL
  OR jsonb_path_exists(page,'$.accounts[*] ? (@.personId != 900102)')
 THEN RAISE EXCEPTION 'Customer account page failed'; END IF;
 page:=promotions.read_my_loyalty_accounts(customer_subject,cursor_id);
 IF jsonb_array_length(page->'accounts') IS DISTINCT FROM 3 OR page->>'nextBeforeId' IS NOT NULL
  OR jsonb_path_exists(page,'$.accounts[*] ? (@.personId != 900102)')
 THEN RAISE EXCEPTION 'Customer account cursor failed: %',page; END IF;
 BEGIN
  PERFORM promotions.read_my_loyalty_accounts('00000000-0000-4000-8000-000000000999',NULL);
  RAISE EXCEPTION 'Unlinked subject could read accounts';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END;
$test$;

ROLLBACK;
