\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?multiline_concurrency}
SET LOCAL bthwani.multiline_concurrency='on';
\endif
\if :{?partial_refund_concurrency}
SET LOCAL bthwani.partial_refund_concurrency='on';
\endif
\if :{?refund_concurrency}
SET LOCAL bthwani.refund_concurrency='on';
\endif
INSERT INTO identity.people(id) VALUES (19997001),(19997002),(19997003),(19997004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19997001-0000-4000-8000-000000000001',19997001),
 ('19997002-0000-4000-8000-000000000001',19997002),
 ('19997003-0000-4000-8000-000000000001',19997003),
 ('19997004-0000-4000-8000-000000000001',19997004);
INSERT INTO operators.operators(id,person_id,state) VALUES (19997001,19997001,'active'),(19997004,19997004,'active'),
 (19997002,19997002,'active'),(19997003,19997003,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES (19997001),(19997002),(19997003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (19997002,19997002,'active');
DO $$
DECLARE op uuid:='19997001-0000-4000-8000-000000000001'; merchant uuid:='19997002-0000-4000-8000-000000000001';
 customer uuid:='19997003-0000-4000-8000-000000000001'; store bigint; a bigint; b bigint; o bigint:=19997021;
 v1 text; v2 text; r jsonb; first_fee bigint; second_fee bigint; entry bigint; account bigint; balance bigint;
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر اختبار البنود');
 ASSERT merchants.save_draft(merchant,store,1,'متجر اختبار البنود','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 a:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف أول','علبة',1001,'YER',20,true);
 b:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف ثان','علبة',1003,'YER',20,true);
 ASSERT finance.credit_customer_wallet(op,19997003,gen_random_uuid(),20000,'YER')>0;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('26010000-0000-4000-8000-000000000001',store,'YER',500,'order_total','platform','wallet','truncate_minor',
   tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES('26010000-0000-4000-8000-000000000001',19997002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES('26010000-0000-4000-8000-000000000001',19997002,19997001,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,19997001,gen_random_uuid() FROM finance.store_agreement_versions
 WHERE id='26010000-0000-4000-8000-000000000001';
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(o,gen_random_uuid(),19997003,store,'pending','YER',4008);
 INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
 SELECT o,id,'صنف','علبة',price_minor,2,
   price_minor*2,stock_id,stock_id FROM catalog.store_items WHERE id IN(a,b);
 PERFORM finance.capture_preview_order_terms(o);
 ASSERT finance.hold_order_payment(customer,o,gen_random_uuid())>0;
 UPDATE commerce.orders SET status='completed' WHERE id=o;
 ASSERT finance.settle_order_by_policy(op,o)>0;
 PERFORM commerce.request_after_delivery_review(customer,o,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,o);
 PERFORM commerce.record_return_inspection(merchant,store,o,a,'receive',2,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,o,b,'receive',2,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,o,a,'inspect',NULL,'apparently_intact');
 PERFORM commerce.record_return_inspection(merchant,store,o,b,'inspect',NULL,'apparently_intact');
 PERFORM finance.attest_return_evidence(op,o,a,finance.return_evidence_version(finance.return_evidence_snapshot(o,a)));
 PERFORM finance.attest_return_evidence(op,o,b,finance.return_evidence_version(finance.return_evidence_snapshot(o,b)));
 IF current_setting('bthwani.multiline_concurrency',true)='on' THEN RETURN; END IF;
 r:=finance.read_partial_inspected_wallet_refund(op,o,b);
 ASSERT r->>'status'='eligible';
 v2:=r->>'evidenceVersion';
 r:=finance.read_partial_inspected_wallet_refund(op,o,a);
 ASSERT r->>'status'='eligible';
 v1:=r->>'evidenceVersion';
 SELECT a.id,a.balance_minor INTO account,balance FROM finance.accounts a JOIN merchants.store_owners so
   ON so.merchant_id=a.owner_id AND so.store_id=store WHERE a.owner_type='merchant' AND a.account_kind='available' AND a.currency='YER';
 UPDATE finance.accounts SET balance_minor=0 WHERE id=account;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,b,gen_random_uuid(),v2,'partial_return_verified')='409'::jsonb;
 UPDATE finance.accounts SET balance_minor=balance WHERE id=account;
 -- Return in reverse item order. Original commission is 200, split 99 and 101.
 r:=finance.refund_partial_inspected_wallet_order(op,o,b,'26000000-0000-4000-8000-000000000002',v2,'partial_return_verified');
 ASSERT r->>'status'='recorded' AND (r->>'amountMinor')::bigint=2006;
 second_fee:=(r->>'platformMinor')::bigint;
 r:=finance.refund_partial_inspected_wallet_order(op,o,a,'26000000-0000-4000-8000-000000000001',v1,'partial_return_verified');
 ASSERT r->>'status'='recorded' AND (r->>'amountMinor')::bigint=2002;
 first_fee:=(r->>'platformMinor')::bigint;
 ASSERT first_fee=99 AND second_fee=101 AND first_fee+second_fee=200;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,a,'26000000-0000-4000-8000-000000000001',v1,'partial_return_verified')=r;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,b,'26000000-0000-4000-8000-000000000001',v2,'partial_return_verified')='409'::jsonb;
 ASSERT finance.customer_partial_inspected_wallet_refund(customer,o,a)->>'status'='recorded';
 ASSERT finance.merchant_partial_inspected_wallet_refund(merchant,o,b)->>'status'='recorded';
 ASSERT finance.customer_partial_inspected_wallet_refund(merchant,o,a)='404'::jsonb;
 ASSERT finance.refund_inspected_wallet_order(op,o,a,gen_random_uuid(),v1,'full_return_verified')='409'::jsonb;
 ASSERT (SELECT count(*) FROM finance.partial_inspected_wallet_refunds WHERE order_id=o)=2;
 ASSERT (SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_refund' AND reference_id=o)=2;
 ASSERT NOT EXISTS (SELECT FROM finance.postings p JOIN finance.journal_entries j ON j.id=p.entry_id
   WHERE j.reference_type='order_refund' AND j.reference_id=o GROUP BY p.entry_id HAVING sum(p.amount_minor)<>0);
 -- A one-unit remainder may carry the last commission minor unit.
 -- It must not debit a zero Merchant share or produce a zero posting.
 a:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف صغير','قطعة',19,'YER',20,true);
 b:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف أخير','قطعة',1,'YER',20,true);
 o:=19997022;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(o,gen_random_uuid(),19997003,store,'pending','YER',20);
 INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
 SELECT o,id,'صنف','قطعة',price_minor,1,price_minor,stock_id,stock_id FROM catalog.store_items WHERE id IN(a,b);
 PERFORM finance.capture_preview_order_terms(o);
 ASSERT finance.hold_order_payment(customer,o,gen_random_uuid())>0;
 UPDATE commerce.orders SET status='completed' WHERE id=o;
 ASSERT finance.settle_order_by_policy(op,o)>0;
 PERFORM commerce.request_after_delivery_review(customer,o,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,o);
 PERFORM commerce.record_return_inspection(merchant,store,o,a,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,o,b,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,o,a,'inspect',NULL,'apparently_intact');
 PERFORM commerce.record_return_inspection(merchant,store,o,b,'inspect',NULL,'apparently_intact');
 PERFORM finance.attest_return_evidence(op,o,a,finance.return_evidence_version(finance.return_evidence_snapshot(o,a)));
 PERFORM finance.attest_return_evidence(op,o,b,finance.return_evidence_version(finance.return_evidence_snapshot(o,b)));
 r:=finance.read_partial_inspected_wallet_refund(op,o,a);
 r:=finance.refund_partial_inspected_wallet_order(op,o,a,gen_random_uuid(),r->>'evidenceVersion','partial_return_verified');
 ASSERT r->>'status'='recorded';
 r:=finance.read_partial_inspected_wallet_refund(op,o,b);
 ASSERT (r->>'merchantMinor')::bigint=0 AND (r->>'platformMinor')::bigint=1;
 r:=finance.refund_partial_inspected_wallet_order(op,o,b,gen_random_uuid(),r->>'evidenceVersion','partial_return_verified');
 ASSERT r->>'status'='recorded';
 entry:=(r->>'refundEntryId')::bigint;
 ASSERT (SELECT count(*) FROM finance.postings WHERE entry_id=entry)=2;
 ASSERT (SELECT sum(amount_minor) FROM finance.postings WHERE entry_id=entry)=0;


 -- An inconsistent other line invalidates the whole allocation.
 o:=19997023;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(o,gen_random_uuid(),19997003,store,'pending','YER',20);
 INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
 SELECT o,id,'صنف','قطعة',CASE WHEN id=a THEN 19 ELSE 2 END,1,price_minor,stock_id,stock_id
 FROM catalog.store_items WHERE id IN(a,b);
 PERFORM finance.capture_preview_order_terms(o);
 ASSERT finance.hold_order_payment(customer,o,gen_random_uuid())>0;
 UPDATE commerce.orders SET status='completed' WHERE id=o;
 ASSERT finance.settle_order_by_policy(op,o)>0;
 PERFORM commerce.request_after_delivery_review(customer,o,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,o);
 PERFORM commerce.record_return_inspection(merchant,store,o,a,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,o,a,'inspect',NULL,'apparently_intact');
 PERFORM finance.attest_return_evidence(op,o,a,finance.return_evidence_version(finance.return_evidence_snapshot(o,a)));
 ASSERT finance.read_partial_inspected_wallet_refund(op,o,a)='409'::jsonb;
 ASSERT finance.read_inspected_wallet_refund(op,o,a)='409'::jsonb;

END;
$$;
\if :{?multiline_concurrency}
COMMIT;
\else
ROLLBACK;
\endif
