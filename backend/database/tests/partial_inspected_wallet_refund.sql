\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?partial_refund_concurrency}
SET LOCAL bthwani.partial_refund_concurrency='on';
\endif
\if :{?refund_concurrency}
SET LOCAL bthwani.refund_concurrency='on';
\endif
INSERT INTO identity.people(id) VALUES (19995001),(19995002),(19995003),(19995004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19995001-0000-4000-8000-000000000001',19995001),
 ('19995002-0000-4000-8000-000000000001',19995002),
 ('19995003-0000-4000-8000-000000000001',19995003),
 ('19995004-0000-4000-8000-000000000001',19995004);
INSERT INTO operators.operators(id,person_id,state) VALUES (19995001,19995001,'active'),(19995004,19995004,'active'),
 (19995002,19995002,'active'),(19995003,19995003,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES (19995001),(19995002),(19995003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (19995002,19995002,'active');
DO $$
DECLARE op uuid:='19995001-0000-4000-8000-000000000001'; merchant uuid:='19995002-0000-4000-8000-000000000001';
 customer uuid:='19995003-0000-4000-8000-000000000001'; other uuid:='19995004-0000-4000-8000-000000000001';
 k uuid:='25000000-0000-4000-8000-000000000001';
 store bigint; item bigint; o bigint; j integer; v text; r jsonb; snap jsonb;
 merchant_acc bigint; revenue_acc bigint; customer_acc bigint; settlement bigint; balance bigint; customer_before bigint;
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر اختبار الاسترداد');
 ASSERT merchants.save_draft(merchant,store,1,'متجر اختبار الاسترداد','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف','علبة',1001,'YER',20,true);
 ASSERT finance.credit_customer_wallet(op,19995003,gen_random_uuid(),15015,'YER')>0;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('25010000-0000-4000-8000-000000000001',store,'YER',500,'order_total','platform','wallet','truncate_minor',
   tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
 VALUES('25010000-0000-4000-8000-000000000001',19995002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES('25010000-0000-4000-8000-000000000001',19995002,19995001,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,19995001,gen_random_uuid() FROM finance.store_agreement_versions
 WHERE id='25010000-0000-4000-8000-000000000001';
 FOR j IN 1..5 LOOP
   o:=19995010+j;
   INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
     VALUES(o,gen_random_uuid(),19995003,store,'pending','YER',CASE WHEN j=2 THEN 1001 ELSE 3003 END);
   INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
     SELECT o,item,'صنف','علبة',1001,CASE WHEN j=2 THEN 1 ELSE 3 END,CASE WHEN j=2 THEN 1001 ELSE 3003 END,stock_id,stock_id FROM catalog.store_items WHERE id=item;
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
   ASSERT commerce.record_return_inspection(merchant,store,o,item,'receive',CASE WHEN j=2 THEN 1 ELSE 2 END,NULL)->>'quantity'=CASE WHEN j=2 THEN '1' ELSE '2' END;
   ASSERT commerce.record_return_inspection(merchant,store,o,item,'inspect',NULL,
       CASE WHEN j=4 THEN 'damaged' ELSE 'apparently_intact' END)->>'condition'=
       CASE WHEN j=4 THEN 'damaged' ELSE 'apparently_intact' END;
   snap:=finance.return_evidence_snapshot(o,item);
   ASSERT finance.attest_return_evidence(op,o,item,finance.return_evidence_version(snap))->>'state'='recorded';
 END LOOP;

 IF current_setting('bthwani.partial_refund_concurrency',true)='on' THEN RETURN; END IF;
 o:=19995011;
 ASSERT finance.read_partial_inspected_wallet_refund(other,o,item)='403'::jsonb;
 ASSERT finance.read_partial_inspected_wallet_refund(customer,o,item)='403'::jsonb;
 ASSERT finance.read_partial_inspected_wallet_refund(merchant,o,item)='403'::jsonb;
 ASSERT finance.read_partial_inspected_wallet_refund(op,19995012,item)='409'::jsonb;
 ASSERT finance.read_partial_inspected_wallet_refund(op,19995014,item)='409'::jsonb;
 ASSERT finance.read_partial_inspected_wallet_refund(op,19995015,item)='409'::jsonb;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb;
 ASSERT finance.refund_partial_inspected_wallet_order(customer,o,item,k,repeat('a',64),'partial_return_verified')='403'::jsonb;
 ASSERT finance.refund_partial_inspected_wallet_order(merchant,o,item,k,repeat('a',64),'partial_return_verified')='403'::jsonb;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,item,k,repeat('a',64),'wrong')='400'::jsonb;
 r:=finance.read_partial_inspected_wallet_refund(op,o,item);
 ASSERT r->>'status'='eligible' AND (r->>'soldQuantity')::integer=3 AND (r->>'returnedQuantity')::integer=2
   AND (r->>'amountMinor')::bigint=2002 AND (r->>'platformMinor')::bigint=100
   AND (r->>'merchantMinor')::bigint=1902;
 v:=r->>'evidenceVersion'; settlement:=(r->>'settlementEntryId')::bigint;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,item,k,repeat('a',64),'partial_return_verified')='409'::jsonb;
 ASSERT finance.customer_partial_inspected_wallet_refund(customer,o,item)='404'::jsonb;
 SELECT p.account_id INTO merchant_acc FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=settlement AND a.owner_type='merchant';
 SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer' AND owner_id=19995003 AND currency='YER';
 SELECT balance_minor INTO balance FROM finance.accounts WHERE id=merchant_acc;
 SELECT balance_minor INTO customer_before FROM finance.accounts WHERE id=customer_acc;
 UPDATE finance.accounts SET balance_minor=0 WHERE id=merchant_acc;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,item,k,v,'partial_return_verified')='409'::jsonb;
 UPDATE finance.accounts SET balance_minor=balance WHERE id=merchant_acc;
 r:=finance.refund_partial_inspected_wallet_order(op,o,item,k,v,'partial_return_verified');
 ASSERT r->>'status'='recorded' AND (r->>'returnedQuantity')::integer=2;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,item,k,v,'partial_return_verified')=r;
 ASSERT finance.read_partial_inspected_wallet_refund(op,o,item)=r;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,item,gen_random_uuid(),v,'partial_return_verified')='409'::jsonb;
 -- The full path cannot reuse a partial refund request, even for another eligible order.
 ASSERT finance.refund_inspected_wallet_order(op,19995012,item,k,v,'full_return_verified')='409'::jsonb;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,gen_random_uuid(),v,'full_return_verified')='409'::jsonb;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=customer_acc)=customer_before+2002;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)=balance-1902;
 ASSERT (SELECT sum(amount_minor) FROM finance.postings WHERE entry_id=(r->>'refundEntryId')::bigint)=0;
 ASSERT finance.customer_partial_inspected_wallet_refund(customer,o,item)=
   r-ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'];
 ASSERT finance.merchant_partial_inspected_wallet_refund(merchant,o,item)=finance.customer_partial_inspected_wallet_refund(customer,o,item);
 ASSERT finance.customer_partial_inspected_wallet_refund(merchant,o,item)='404'::jsonb;
 ASSERT finance.merchant_partial_inspected_wallet_refund(customer,o,item)='404'::jsonb;
 -- Reverse request reuse in the other direction.
 r:=finance.read_inspected_wallet_refund(op,19995012,item);
 ASSERT r->>'status'='eligible';
 ASSERT finance.refund_inspected_wallet_order(op,19995012,item,k,r->>'evidenceVersion','full_return_verified')='409'::jsonb;
 BEGIN
   UPDATE finance.partial_inspected_wallet_refunds SET reason='partial_return_verified' WHERE order_id=o;
   RAISE EXCEPTION 'Partial refund evidence was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
END;
$$;
\if :{?partial_refund_concurrency}
COMMIT;
\else
ROLLBACK;
\endif
