-- Isolated owner-level evidence checks. All synthetic facts are rolled back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (910001),(910002),(910003),(910005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000910001',910001),
 ('00000000-0000-4000-8000-000000910003',910003),
 ('00000000-0000-4000-8000-000000910005',910005);
INSERT INTO operators.operators(id,person_id,state) VALUES(910003,910003,'active');
INSERT INTO merchants.stores(id,name) VALUES(910010,'Synthetic');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(910002,910002,'active');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(910010,910002);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
SELECT n,('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,910001,910010,'accepted','XTS',1000
FROM generate_series(910101,910109) n;
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
SELECT n,n*10+k,'Synthetic','unit',v,1,v,
 '00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000022'
FROM generate_series(910101,910109) n CROSS JOIN (VALUES(1,300),(2,200),(3,500)) l(k,v);
UPDATE commerce.order_items SET unit_price_minor=CASE item_id WHEN 9101061 THEN 1 WHEN 9101063 THEN 799 ELSE unit_price_minor END,
 line_total_minor=CASE item_id WHEN 9101061 THEN 1 WHEN 9101063 THEN 799 ELSE line_total_minor END
 WHERE order_id=910106;
INSERT INTO finance.order_tenders(order_id,mode) VALUES (910102,'mixed'),(910103,'cash'),(910106,'mixed'),(910107,'mixed'),(910108,'cash');
INSERT INTO finance.order_tender_splits(order_id,wallet_minor,cash_minor,currency) VALUES(910102,600,400,'XTS'),(910106,601,399,'XTS'),(910107,600,400,'XTS');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source)
SELECT n,1250,'preview_default' FROM generate_series(910101,910109) n;
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor) VALUES
 (910001,'customer',910001,'available','XTS',0),(910002,'platform',0,'escrow','XTS',1600),
 (910003,'merchant',910002,'available','XTS',0),(910004,'platform',0,'revenue','XTS',0);
INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES(910010,910010,'Synthetic',910003);
INSERT INTO finance.captain_coverage_totals VALUES(910005,'XTS',400);
INSERT INTO fulfillment.captains(person_id,active) VALUES(910005,true);
INSERT INTO finance.accounts(id,owner_type,owner_id,account_kind,currency,balance_minor) VALUES
 (910005,'captain',910005,'available','XTS',250),(910006,'captain',910005,'earned','XTS',150);
UPDATE commerce.orders SET handover_method='delivery',delivery_source='bthwani',
 delivery_service_area_id=910010,delivery_city_name='City',delivery_service_area_name='Area',
 delivery_address='Address',recipient_name='Recipient' WHERE id IN (910102,910103,910107,910108);
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES('00000000-0000-4000-8000-000000910010',910010,'XTS',1250,'order_total','platform',
 CASE WHEN current_setting('bthwani.verify_choice_agreement',true)='on' THEN 'choice' ELSE 'mixed' END,'truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES('00000000-0000-4000-8000-000000910011',910010,'XTS',1250,'order_total','platform',
 CASE WHEN current_setting('bthwani.verify_choice_agreement',true)='on' THEN 'choice' ELSE 'cash' END,'truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
UPDATE finance.order_commission_terms SET source='preview_agreement',
 agreement_version_id='00000000-0000-4000-8000-000000910011' WHERE order_id IN (910103,910108);
UPDATE finance.order_commission_terms SET source='preview_agreement',
 agreement_version_id='00000000-0000-4000-8000-000000910010' WHERE order_id IN (910102,910107);
INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(910102,910005,'authorized'),(910103,910005,'delivered'),(910107,910005,'delivered'),(910108,910005,'delivered');
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor)
VALUES (9101011,'order_hold:910101','order_hold',910101,'XTS',1000),
       (9101021,'order_hold:910102','order_hold',910102,'XTS',600);
INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES
 (9101011,910001,-1000),(9101011,910002,1000),(9101021,910001,-600),(9101021,910002,600);
INSERT INTO finance.order_payment_attempts(request_id,order_id,customer_person_id,order_revision,amount_minor,currency,hold_entry_id)
VALUES ('00000000-0000-4000-8000-000000910101',910101,910001,1,1000,'XTS',9101011),
       ('00000000-0000-4000-8000-000000910102',910102,910001,1,1000,'XTS',9101021);
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency,redeemed_count)
OVERRIDING SYSTEM VALUE VALUES (910001,910010,'TEST','Synthetic','fixed_minor',200,'XTS',1);
INSERT INTO promotions.order_redemptions(order_id,coupon_id,store_id,code,title,funding_source,discount_type,
 discount_value,currency,subtotal_minor,discount_minor,final_total_minor)
VALUES(910104,910001,910010,'TEST','Synthetic','merchant','fixed_minor',200,'XTS',1000,200,800);
UPDATE commerce.orders SET total_minor=800 WHERE id=910104;
-- Replica mode bypasses the order insert trigger.
INSERT INTO finance.order_beneficiaries(order_id,merchant_id)
SELECT id,910002 FROM commerce.orders WHERE id BETWEEN 910101 AND 910109;
SET LOCAL session_replication_role=origin;

DO $allocation$
BEGIN
 IF finance.exact_tender_allocation(200,250,150,250,150) IS DISTINCT FROM '{"walletMinor":125,"cashMinor":75}'::jsonb
  OR finance.exact_tender_allocation(1,250,150,250,150) IS NOT NULL
  OR finance.exact_tender_allocation(200,250,150,124,150) IS NOT NULL
  OR finance.exact_tender_allocation(200,250,150,250,74) IS NOT NULL
  OR finance.exact_tender_allocation(401,250,150,250,150) IS NOT NULL
  OR finance.exact_tender_allocation(1,0,0,0,0) IS NOT NULL
 THEN RAISE EXCEPTION 'Exact tender allocation invariant failed'; END IF;
END $allocation$;

DO $$
DECLARE q jsonb; p uuid; n bigint; k bigint; prior jsonb;
BEGIN
 -- Two reductions on one original wallet hold, followed by cancellation.
 FOR k IN 1..2 LOOP
  n:=910101; p:=('00000000-0000-4000-8000-'||lpad((910200+k)::text,12,'0'))::uuid;
  q:=finance.quote_order_item_removal(n,ARRAY[n*10+k]);
  IF q IS NULL OR (q->>'newTotalMinor')::bigint<>(CASE k WHEN 1 THEN 700 ELSE 500 END)
    OR (q->>'walletReleaseMinor')::bigint<>(CASE k WHEN 1 THEN 300 ELSE 200 END)
  THEN RAISE EXCEPTION 'Wallet quote mismatch %',q; END IF;
  INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
   VALUES(p,n,k,910002,ARRAY[n*10+k],'Synthetic',q);
  PERFORM promotions.apply_order_item_adjustment(n,p,q);
  PERFORM finance.apply_order_item_adjustment(n,p,q);
  INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
   VALUES(p,p,910001,true,k+1);
  UPDATE commerce.orders SET revision=k+1 WHERE id=n;
 END LOOP;
 IF (SELECT balance_minor FROM finance.accounts WHERE id=910001)<>500
  OR (SELECT total_minor FROM commerce.effective_order_economics WHERE order_id=910101)<>500
  OR (SELECT total_minor FROM commerce.orders WHERE id=910101)<>1000
 THEN RAISE EXCEPTION 'Wallet original or effective facts changed incorrectly'; END IF;
 UPDATE commerce.orders SET status='cancelled' WHERE id=910101;
 k:=finance.release_order_hold('00000000-0000-4000-8000-000000910001',910101);
 IF k<=0 OR NOT finance.wallet_order_transfer_evidence(910101,true)
  OR (SELECT balance_minor FROM finance.accounts WHERE id=910001)<>1000
 THEN RAISE EXCEPTION 'Cancellation did not release remaining wallet'; END IF;

 -- Mixed: exact proportional release and effective settlement.
 IF NOT finance.reserve_platform_cod(910102,910005,1) THEN
  RAISE EXCEPTION 'Initial COD reservation failed'; END IF;
 n:=910102; p:='00000000-0000-4000-8000-000000910212';
 q:=finance.quote_order_item_removal(n,ARRAY[n*10+1]);
 IF q IS NULL OR (q->>'walletReleaseMinor')::bigint<>180 OR (q->>'newCashMinor')::bigint<>280
 THEN RAISE EXCEPTION 'Mixed quote mismatch %',q; END IF;
 INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
 VALUES(p,n,1,910002,ARRAY[n*10+1],'Synthetic',q);
 PERFORM promotions.apply_order_item_adjustment(n,p,q);
 PERFORM finance.apply_order_item_adjustment(n,p,q);
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES(p,p,910001,true,2);
 UPDATE commerce.orders SET revision=2 WHERE id=n;
 IF finance.order_item_held_minor(n)<>420 THEN RAISE EXCEPTION 'Mixed hold mismatch'; END IF;
 IF NOT EXISTS(SELECT FROM finance.cod_reservations WHERE order_id=n AND assignment_revision=1 AND state='released')
  OR NOT EXISTS(SELECT FROM finance.cod_reservations r JOIN finance.cod_source_allocations a
    USING(order_id,assignment_revision) WHERE r.order_id=n AND r.assignment_revision=2
    AND r.state='reserved' AND r.amount_minor=280 AND a.funded_minor=250 AND a.earned_minor=30)
 THEN RAISE EXCEPTION 'COD reservation was not resized correctly'; END IF;
 UPDATE fulfillment.deliveries SET stage='delivered' WHERE order_id=n;
 IF (finance.record_cod_collection_actual('00000000-0000-4000-8000-000000910005',n,
    '00000000-0000-4000-8000-000000910316',280)->>'amountMinor')::bigint IS DISTINCT FROM 280::bigint
 THEN RAISE EXCEPTION 'Effective COD collection failed'; END IF;
 UPDATE commerce.orders SET status='completed' WHERE id=n;
 IF finance.order_payment_source(n) IS DISTINCT FROM 'mixed' THEN RAISE EXCEPTION 'Mixed payment evidence failed'; END IF;

 -- Unpaid cash does not create a wallet credit.
 n:=910103; p:='00000000-0000-4000-8000-000000910213';
 q:=finance.quote_order_item_removal(n,ARRAY[n*10+1]);
 IF q IS NULL OR (q->>'walletReleaseMinor')::bigint<>0 OR (q->>'newCashMinor')::bigint<>700
 THEN RAISE EXCEPTION 'Cash quote mismatch %',q; END IF;
 INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
 VALUES(p,n,1,910002,ARRAY[n*10+1],'Synthetic',q);
 PERFORM promotions.apply_order_item_adjustment(n,p,q);
 PERFORM finance.apply_order_item_adjustment(n,p,q);
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES(p,p,910001,true,2);
 UPDATE commerce.orders SET revision=2 WHERE id=n;
 -- Captured merchant coupon remains redeemed and is capped against remaining subtotal.
 n:=910104; p:='00000000-0000-4000-8000-000000910214';
 q:=finance.quote_order_item_removal(n,ARRAY[n*10+1]);
 IF q IS NULL OR (q->>'newTotalMinor')::bigint<>500 OR (q->>'discountMinor')::bigint<>200
   OR (q->>'walletReleaseMinor')::bigint<>0 THEN RAISE EXCEPTION 'Coupon quote mismatch %',q; END IF;
 INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
 VALUES(p,n,1,910002,ARRAY[n*10+1],'Synthetic',q);
 PERFORM promotions.apply_order_item_adjustment(n,p,q);
 PERFORM finance.apply_order_item_adjustment(n,p,q);
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES(p,p,910001,true,2);
 UPDATE commerce.orders SET revision=2 WHERE id=n;
 IF (SELECT redeemed_count FROM promotions.coupons WHERE id=910001)<>1
  OR (SELECT discount_minor FROM promotions.order_redemptions WHERE order_id=n)<>200
  OR NOT finance.order_item_adjustment_evidence(n)
 THEN RAISE EXCEPTION 'Coupon historical evidence changed'; END IF;
 PERFORM promotions.release_order_coupon(n);
 IF (SELECT redeemed_count FROM promotions.coupons WHERE id=910001)<>0
  OR promotions.release_order_coupon(n) THEN RAISE EXCEPTION 'Coupon cancellation replay failed'; END IF;
 -- Payment after an unpaid adjustment holds the effective amount, and settlement
 -- applies the captured commission once to that amount.
 n:=910105; p:='00000000-0000-4000-8000-000000910215';
 q:=finance.quote_order_item_removal(n,ARRAY[n*10+1]);
 IF q IS NULL OR (q->>'walletReleaseMinor')::bigint<>0 THEN RAISE EXCEPTION 'Unpaid wallet quote failed'; END IF;
 INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
 VALUES(p,n,1,910002,ARRAY[n*10+1],'Synthetic',q);
 PERFORM promotions.apply_order_item_adjustment(n,p,q);
 PERFORM finance.apply_order_item_adjustment(n,p,q);
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES(p,p,910001,true,2);
 UPDATE commerce.orders SET revision=2 WHERE id=n;
 k:=finance.hold_order_payment_fenced('00000000-0000-4000-8000-000000910001',n,
   '00000000-0000-4000-8000-000000910315',2,700,'XTS');
 IF k<=0 OR finance.order_item_held_minor(n) IS DISTINCT FROM 700::bigint
  OR (finance.read_order_payment_attempt('00000000-0000-4000-8000-000000910001',n,
     '00000000-0000-4000-8000-000000910315')->>'state') IS DISTINCT FROM 'held'
 THEN RAISE EXCEPTION 'Effective wallet payment failed'; END IF;
 UPDATE commerce.orders SET status='completed' WHERE id=n;
 k:=finance.settle_completed_order('00000000-0000-4000-8000-000000910003',910010,n,1250);
 IF k<=0 OR NOT finance.has_verified_order_payment(n)
  OR (SELECT amount_minor FROM finance.journal_entries WHERE id=k)<>700
  OR (SELECT balance_minor FROM finance.accounts WHERE id=910004)<>87
  OR (SELECT balance_minor FROM finance.accounts WHERE id=910003)<>613
  OR (finance.read_order_payment_attempt('00000000-0000-4000-8000-000000910001',n,
     '00000000-0000-4000-8000-000000910315')->>'state') IS DISTINCT FROM 'settled'
 THEN RAISE EXCEPTION 'Effective settlement failed'; END IF;
 k:=finance.settle_completed_order('00000000-0000-4000-8000-000000910003',910010,910102,1250);
 IF k<=0 OR NOT finance.has_verified_order_payment(910102)
   OR (SELECT amount_minor FROM finance.journal_entries WHERE id=k)<>700
 THEN RAISE EXCEPTION 'Effective mixed settlement failed'; END IF;
 -- Collection and settlement must remain independently verifiable after
 -- custody, including orders with no item adjustment.
 UPDATE finance.accounts SET balance_minor=balance_minor+3000 WHERE id IN (910001,910005);
 UPDATE finance.captain_coverage_totals SET balance_minor=balance_minor+3000 WHERE captain_id=910005;
 FOR n IN SELECT unnest(ARRAY[910107,910109]::bigint[]) LOOP
  k:=finance.hold_order_payment_fenced('00000000-0000-4000-8000-000000910001',n,
    ('00000000-0000-4000-8000-'||lpad((n+100)::text,12,'0'))::uuid,1,1000,'XTS');
  IF k<=0 THEN RAISE EXCEPTION 'Unadjusted hold failed %: %',n,k; END IF;
 END LOOP;
 FOR n IN SELECT unnest(ARRAY[910103,910107,910108]::bigint[]) LOOP
  IF NOT finance.reserve_platform_cod(n,910005,CASE WHEN n=910103 THEN 2 ELSE 1 END)
   THEN RAISE EXCEPTION 'COD reservation failed %',n; END IF;
  k:=CASE WHEN n=910103 THEN 700 WHEN n=910107 THEN 400 ELSE 1000 END;
  IF (finance.record_cod_collection_actual('00000000-0000-4000-8000-000000910005',n,
    ('00000000-0000-4000-8000-'||lpad((n+300)::text,12,'0'))::uuid,k)->>'amountMinor')::bigint IS DISTINCT FROM k
   THEN RAISE EXCEPTION 'COD collection failed %',n; END IF;
  IF (finance.record_cod_collection_actual('00000000-0000-4000-8000-000000910005',n,
    ('00000000-0000-4000-8000-'||lpad((n+300)::text,12,'0'))::uuid,k)->>'amountMinor')::bigint IS DISTINCT FROM k OR
    finance.record_cod_collection_actual('00000000-0000-4000-8000-000000910005',n,gen_random_uuid(),k+1)<>'409'::jsonb
   THEN RAISE EXCEPTION 'COD replay or amount fencing failed %',n; END IF;
  IF finance.order_payment_source(n) IS DISTINCT FROM (CASE WHEN n=910107 THEN 'mixed' ELSE 'cash' END)
   THEN RAISE EXCEPTION 'COD source evidence failed %',n; END IF;
  UPDATE commerce.orders SET status='completed' WHERE id=n;
  k:=finance.settle_completed_order('00000000-0000-4000-8000-000000910003',910010,n,1250);
  IF k<=0 OR NOT finance.has_verified_order_payment(n)
   OR NOT finance.order_settlement_postings_evidence(n)
   THEN RAISE EXCEPTION 'COD settlement evidence failed %: %',n,k; END IF;
 END LOOP;
 n:=910109;
 UPDATE commerce.orders SET status='completed' WHERE id=n;
 k:=finance.settle_completed_order('00000000-0000-4000-8000-000000910003',910010,n,1250);
 IF k<=0 OR NOT finance.has_verified_order_payment(n)
  OR (finance.read_order_payment_attempt('00000000-0000-4000-8000-000000910001',n,
    '00000000-0000-4000-8000-000000910209')->>'state') IS DISTINCT FROM 'settled'
 THEN RAISE EXCEPTION 'Unadjusted wallet settlement readback failed %',k; END IF;
 IF finance.quote_order_item_removal(910106,ARRAY[9101061::bigint]) IS NOT NULL
 THEN RAISE EXCEPTION 'Inexact mixed allocation must require review'; END IF;
END $$;
ROLLBACK;
