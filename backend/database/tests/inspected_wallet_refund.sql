\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?refund_concurrency}
SET LOCAL bthwani.refund_concurrency='on';
\endif
INSERT INTO identity.people(id) VALUES (19994001),(19994002),(19994003),(19994004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19994001-0000-4000-8000-000000000001',19994001),
 ('19994002-0000-4000-8000-000000000001',19994002),
 ('19994003-0000-4000-8000-000000000001',19994003),
 ('19994004-0000-4000-8000-000000000001',19994004);
INSERT INTO operators.operators(id,person_id,state) VALUES (19994001,19994001,'active'),(19994004,19994004,'active'),
 (19994002,19994002,'active'),(19994003,19994003,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES (19994001),(19994002),(19994003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (19994002,19994002,'active');
DO $$
DECLARE op uuid:='19994001-0000-4000-8000-000000000001'; merchant uuid:='19994002-0000-4000-8000-000000000001';
 customer uuid:='19994003-0000-4000-8000-000000000001'; other uuid:='19994004-0000-4000-8000-000000000001';
 k uuid:='24000000-0000-4000-8000-000000000001';
 store bigint; item bigint; o bigint; j integer; v text; r jsonb; snap jsonb;
 merchant_acc bigint; revenue_acc bigint; customer_acc bigint; settlement bigint; balance bigint;
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر اختبار الاسترداد');
 ASSERT merchants.save_draft(merchant,store,1,'متجر اختبار الاسترداد','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف','علبة',1001,'YER',20,true);
 ASSERT finance.credit_customer_wallet(op,19994003,gen_random_uuid(),5005,'YER')>0;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('24010000-0000-4000-8000-000000000001',store,'YER',500,'order_total','platform','wallet','truncate_minor',
   tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
 VALUES('24010000-0000-4000-8000-000000000001',19994002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES('24010000-0000-4000-8000-000000000001',19994002,19994001,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,19994001,gen_random_uuid() FROM finance.store_agreement_versions
 WHERE id='24010000-0000-4000-8000-000000000001';
 FOR j IN 1..5 LOOP
   o:=19994010+j;
   INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
     VALUES(o,gen_random_uuid(),19994003,store,'pending','YER',1001);
   INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
     SELECT o,item,'صنف','علبة',1001,1,1001,stock_id,stock_id FROM catalog.store_items WHERE id=item;
   IF j=5 THEN
     INSERT INTO finance.order_commission_terms(order_id,commission_bps,source) VALUES(o,500,'preview_configured');
   ELSE
     PERFORM finance.capture_preview_order_terms(o);
   END IF;
   ASSERT finance.hold_order_payment(customer,o,gen_random_uuid())>0;
   UPDATE commerce.orders SET status='completed' WHERE id=o;
   ASSERT finance.settle_order_by_policy(op,o)>0;
   PERFORM commerce.request_after_delivery_review(customer,o,'damaged_item');
   PERFORM commerce.ack_after_delivery_review(merchant,store,o);
   ASSERT commerce.record_return_inspection(merchant,store,o,item,'receive',1,NULL)->>'quantity'='1';
   ASSERT commerce.record_return_inspection(merchant,store,o,item,'inspect',NULL,
       CASE WHEN j=4 THEN 'damaged' ELSE 'apparently_intact' END)->>'condition'=
       CASE WHEN j=4 THEN 'damaged' ELSE 'apparently_intact' END;
   snap:=finance.return_evidence_snapshot(o,item);
   ASSERT finance.attest_return_evidence(op,o,item,finance.return_evidence_version(snap))->>'state'='recorded';
 END LOOP;
 IF current_setting('bthwani.refund_concurrency',true)='on' THEN RETURN; END IF;
 o:=19994011;
 ASSERT finance.read_inspected_wallet_refund(other,o,item)='403'::jsonb;
 ASSERT finance.read_inspected_wallet_refund(customer,o,item)='403'::jsonb;
 ASSERT finance.read_inspected_wallet_refund(merchant,o,item)='403'::jsonb;
 ASSERT finance.refund_inspected_wallet_order(customer,o,item,k,repeat('a',64),'full_return_verified')='403'::jsonb;
 ASSERT finance.refund_inspected_wallet_order(merchant,o,item,k,repeat('a',64),'full_return_verified')='403'::jsonb;
 ASSERT finance.read_inspected_wallet_refund(op,19994015,item)='409'::jsonb;
 ASSERT finance.refund_inspected_wallet_order(other,o,item,k,repeat('a',64),'full_return_verified')='403'::jsonb;
 ASSERT finance.read_inspected_wallet_refund(op,19994014,item)='409'::jsonb;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,k,repeat('a',64),'wrong')='400'::jsonb;
 r:=finance.read_inspected_wallet_refund(op,o,item);
 ASSERT r->>'status'='eligible' AND (r->>'amountMinor')::bigint=1001
   AND (r->>'walletMinor')::bigint=1001 AND (r->>'cashMinor')::bigint=0
   AND (r->>'merchantMinor')::bigint=951 AND (r->>'platformMinor')::bigint=50;
 v:=r->>'evidenceVersion'; settlement:=(r->>'settlementEntryId')::bigint;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,k,repeat('a',64),'full_return_verified')='409'::jsonb;
 ASSERT finance.customer_inspected_wallet_refund(customer,o,item)='404'::jsonb;
 SELECT p.account_id INTO merchant_acc FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=settlement AND a.owner_type='merchant';
 SELECT p.account_id INTO revenue_acc FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=settlement AND a.account_kind='revenue';
 SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer' AND owner_id=19994003 AND currency='YER';
 SELECT balance_minor INTO balance FROM finance.accounts WHERE id=merchant_acc;
 UPDATE finance.accounts SET balance_minor=0 WHERE id=merchant_acc;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,k,v,'full_return_verified')='409'::jsonb;
 UPDATE finance.accounts SET balance_minor=balance WHERE id=merchant_acc;
 -- Corrupt an original posting and captured settlement rate in this disposable fixture.
 UPDATE finance.postings SET amount_minor=950 WHERE entry_id=settlement AND account_id=merchant_acc;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,k,v,'full_return_verified')='409'::jsonb;
 UPDATE finance.postings SET amount_minor=951 WHERE entry_id=settlement AND account_id=merchant_acc;
 UPDATE finance.journal_entries SET settled_commission_bps=501 WHERE id=settlement;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,k,v,'full_return_verified')='409'::jsonb;
 UPDATE finance.journal_entries SET settled_commission_bps=500 WHERE id=settlement;
 r:=finance.refund_inspected_wallet_order(op,o,item,k,v,'full_return_verified');
 ASSERT r->>'status'='recorded';
 ASSERT finance.refund_inspected_wallet_order(op,o,item,k,v,'full_return_verified')=r;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)=r;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,gen_random_uuid(),v,'full_return_verified')='409'::jsonb;
 ASSERT finance.refund_inspected_wallet_order(op,19994012,item,k,v,'full_return_verified')='409'::jsonb;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=customer_acc)=1001;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)=balance-951;
 ASSERT (SELECT sum(amount_minor) FROM finance.postings WHERE entry_id=(r->>'refundEntryId')::bigint)=0;
 ASSERT finance.customer_inspected_wallet_refund(customer,o,item)=
    r-ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'];
 ASSERT finance.merchant_inspected_wallet_refund(merchant,o,item)=finance.customer_inspected_wallet_refund(customer,o,item);
 ASSERT finance.customer_inspected_wallet_refund(merchant,o,item)='404'::jsonb;
 ASSERT finance.merchant_inspected_wallet_refund(customer,o,item)='404'::jsonb;
 ASSERT NOT EXISTS(SELECT FROM finance.inspected_wallet_refunds WHERE order_id<>o AND order_id BETWEEN 19994011 AND 19994015);
 BEGIN
   UPDATE finance.inspected_wallet_refunds SET reason='full_return_verified' WHERE order_id=o;
   RAISE EXCEPTION 'Refund evidence was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
END;
$$;
\if :{?refund_concurrency}
COMMIT;
\else
ROLLBACK;
\endif
