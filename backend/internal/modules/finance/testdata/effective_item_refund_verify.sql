-- Run after checkout_saleable_verify.sql in an isolated database.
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
SET LOCAL session_replication_role=replica;
INSERT INTO operators.operators(id,person_id,state) VALUES(902003,902003,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES(902003);
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
VALUES('00000000-0000-4000-8000-000000902080',902002,'USD',1250,'order_total','platform','wallet','truncate_minor',
 tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
VALUES('00000000-0000-4000-8000-000000902080',902002,'USD',tstzrange('2020-01-01','2100-01-01','[)'),902003,
 '00000000-0000-4000-8000-000000902080');
INSERT INTO promotions.coupons(store_id,code,title,discount_type,discount_value,currency)
 VALUES(902002,'HALF','Synthetic half','percent_bps',5000,NULL);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 merchant uuid:='00000000-0000-4000-8000-000000902002';
 operator_id uuid:='00000000-0000-4000-8000-000000902003';
 n bigint; settled bigint; account_id bigint; k integer; proposal uuid; request uuid; result jsonb; v text; att jsonb; candidate jsonb; page jsonb; row jsonb;
BEGIN
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+5000 WHERE id=account_id;
 FOR k IN 1..3 LOOP
  n:=commerce.create_order_with_tender(customer,902002,('00000000-0000-4000-8000-'||lpad((902100+k*10)::text,12,'0'))::uuid,
   ARRAY[902002::bigint,902024::bigint],ARRAY[2,1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,
   CASE WHEN k=1 THEN 'FREE' WHEN k=3 THEN 'HALF' ELSE NULL END,'wallet',false);
  IF n<=0 THEN RAISE EXCEPTION 'Checkout failed %',n; END IF;
  IF finance.hold_order_payment_fenced(customer,n,('00000000-0000-4000-8000-'||lpad((902101+k*10)::text,12,'0'))::uuid,
    1,CASE WHEN k=1 THEN 300 WHEN k=3 THEN 200 ELSE 400 END,'USD')<=0
    OR commerce.transition_store_order(merchant,902002,n,1,'accept')<>2
  THEN RAISE EXCEPTION 'Payment or acceptance failed'; END IF;
  proposal:=('00000000-0000-4000-8000-'||lpad((902102+k*10)::text,12,'0'))::uuid;
  request:=('00000000-0000-4000-8000-'||lpad((902103+k*10)::text,12,'0'))::uuid;
  result:=commerce.propose_order_item_removal(merchant,902002,n,2,proposal,ARRAY[902024::bigint],'Unavailable');
  IF result->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Proposal failed %',result; END IF;
  result:=commerce.decide_order_item_removal(customer,n,proposal,2,request,true);
  IF result->>'state' IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION 'Consent failed %',result; END IF;
  IF commerce.transition_store_order(merchant,902002,n,3,'mark_ready')<>4
   OR commerce.transition_store_order(merchant,902002,n,4,'complete')<>5
  THEN RAISE EXCEPTION 'Completion failed'; END IF;
  -- Attach the synthetic preview agreement captured by this fixture.
  PERFORM set_config('session_replication_role','replica',true);
  UPDATE finance.order_commission_terms SET source='preview_agreement',
   agreement_version_id='00000000-0000-4000-8000-000000902080',commission_bps=1250 WHERE order_id=n;
  PERFORM set_config('session_replication_role','origin',true);
  settled:=finance.settle_completed_order(merchant,902002,n,1250);
  IF settled<=0 OR NOT finance.has_verified_order_payment(n) THEN
   RAISE EXCEPTION 'Settlement failed % source %',settled,finance.order_payment_source(n); END IF;
  PERFORM commerce.request_after_delivery_review(customer,n,'wrong_item');
  PERFORM commerce.ack_after_delivery_review(merchant,902002,n);
  IF commerce.record_return_inspection(merchant,902002,n,902024,'receive',1,NULL) IS DISTINCT FROM '404'::jsonb
  THEN RAISE EXCEPTION 'Removed line accepted for inspection'; END IF;
  IF jsonb_typeof(commerce.record_return_inspection(merchant,902002,n,902002,'receive',
     CASE WHEN k IN (1,3) THEN 1 ELSE 2 END,NULL))<>'object'
   OR jsonb_typeof(commerce.record_return_inspection(merchant,902002,n,902002,'inspect',NULL,'apparently_intact'))<>'object'
  THEN RAISE EXCEPTION 'Remaining line inspection failed'; END IF;
  IF finance.return_evidence_snapshot(n,902024) IS NOT NULL
   OR finance.inspected_wallet_refund_candidate(n,902024) IS DISTINCT FROM '404'::jsonb
  THEN RAISE EXCEPTION 'Removed line evidence was available'; END IF;
  v:=finance.return_evidence_version(finance.return_evidence_snapshot(n,902002));
  IF finance.return_evidence_snapshot(n,902002)#>>'{detail,paymentState}' IS DISTINCT FROM 'settled'
  THEN RAISE EXCEPTION 'Effective settlement snapshot failed'; END IF;
  page:=finance.read_return_payment_evidence_with_coupons(operator_id,NULL,NULL,true);
  SELECT value INTO row FROM jsonb_array_elements(page->'items') WHERE value->>'orderId'=n::text;
  IF row->>'orderTotalMinor' IS DISTINCT FROM (CASE WHEN k=2 THEN '200' ELSE '100' END)
   OR (k IN (1,3) AND (row#>>'{coupon,finalTotalMinor}' IS DISTINCT FROM '100'
       OR row#>>'{coupon,subtotalMinor}' IS DISTINCT FROM '200'
       OR row#>>'{coupon,lineCount}' IS DISTINCT FROM '1'
       OR jsonb_array_length(row#>'{coupon,lines}') IS DISTINCT FROM 1
       OR row#>>'{coupon,lines,0,itemId}' IS DISTINCT FROM '902002'
       OR row#>>'{coupon,lines,0,quantity}' IS DISTINCT FROM '2'
       OR row#>>'{coupon,lines,0,lineTotalMinor}' IS DISTINCT FROM '200'
       OR row#>>'{coupon,discountType}' IS DISTINCT FROM (CASE WHEN k=1 THEN 'fixed_minor' ELSE 'percent_bps' END)
       OR row#>>'{coupon,discountValue}' IS DISTINCT FROM (CASE WHEN k=1 THEN '100' ELSE '5000' END)
       OR row#>>'{coupon,discountMinor}' IS DISTINCT FROM '100'))
  THEN RAISE EXCEPTION 'Effective return projection failed %',row; END IF;
  att:=finance.attest_return_coupon_evidence(operator_id,n,902002,v,k IN (1,3));
  IF att->>'state' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'Attestation failed %',att; END IF;
  IF k IN (1,3) THEN
   candidate:=finance.partial_inspected_wallet_refund_candidate(n,902002);
   IF candidate->>'amountMinor' IS DISTINCT FROM '50' THEN RAISE EXCEPTION 'Coupon allocation failed %',candidate; END IF;
   result:=finance.refund_partial_inspected_wallet_order(operator_id,n,902002,
    ('00000000-0000-4000-8000-'||lpad((902104+k*10)::text,12,'0'))::uuid,candidate->>'evidenceVersion','partial_return_verified');
   IF result->>'amountMinor' IS DISTINCT FROM '50'
    OR finance.refund_partial_inspected_wallet_order(operator_id,n,902002,
     ('00000000-0000-4000-8000-'||lpad((902104+k*10)::text,12,'0'))::uuid,candidate->>'evidenceVersion','partial_return_verified') IS DISTINCT FROM result
   THEN RAISE EXCEPTION 'Partial refund replay failed %',result; END IF;
  ELSE
   candidate:=finance.inspected_wallet_refund_candidate(n,902002);
   IF candidate->>'amountMinor' IS DISTINCT FROM '200' THEN RAISE EXCEPTION 'Full allocation failed %',candidate; END IF;
   result:=finance.refund_inspected_wallet_order(operator_id,n,902002,
    '00000000-0000-4000-8000-000000902092',candidate->>'evidenceVersion','full_return_verified');
   IF result->>'amountMinor' IS DISTINCT FROM '200'
    OR finance.refund_inspected_wallet_order(operator_id,n,902002,
     '00000000-0000-4000-8000-000000902092',candidate->>'evidenceVersion','full_return_verified') IS DISTINCT FROM result
   THEN RAISE EXCEPTION 'Full refund replay failed %',result; END IF;
  END IF;
 END LOOP;
END $test$;
ROLLBACK;
