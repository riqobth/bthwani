\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92901),(92902),(92903),(92904);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92901000-0000-4000-8000-000000000001',92901),
 ('92902000-0000-4000-8000-000000000001',92902),
 ('92903000-0000-4000-8000-000000000001',92903),
 ('92904000-0000-4000-8000-000000000001',92904);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92902,92902,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (92904,92904,'active');
INSERT INTO fulfillment.captains(person_id,active) VALUES (92903,true);
DO $$
<<fixture>>
DECLARE
 customer uuid:='92901000-0000-4000-8000-000000000001';
 merchant uuid:='92902000-0000-4000-8000-000000000001';
 captain uuid:='92903000-0000-4000-8000-000000000001';
 operator uuid:='92904000-0000-4000-8000-000000000001';
 store_id bigint;
 revenue_before bigint;
BEGIN
 SELECT coalesce(sum(balance_minor),0) INTO revenue_before FROM finance.accounts
 WHERE owner_type='platform' AND account_kind='revenue' AND currency='YER';
 store_id:=merchants.create_draft(merchant,'92902000-0000-4000-8000-000000000002','متجر الاختبار');
 ASSERT merchants.save_draft(merchant,store_id,1,'متجر الاختبار','مدينة','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(operator,store_id,2,'publish','')=3;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES (9290101,'92901000-0000-4000-8000-000000000101',92901,store_id,'completed','YER',2500);
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES (9290101,92903,'delivered');
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE provider_subject=customer AND id=9290101)='unpaid';
 ASSERT finance.record_cod_collection(captain,9290101,'92903000-0000-4000-8000-0000000000aa')->>'status'='collected';
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE provider_subject=customer AND id=9290101)='cash_collected';
 ASSERT finance.settle_cod_handover(operator,9290101,'92904000-0000-4000-8000-0000000000bb')->>'status'='handed_over';
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE provider_subject=customer AND id=9290101)='cash_handed_over';
 ASSERT NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:9290101');
 ASSERT finance.settle_order_by_policy(operator,9290101)=-1;
 -- Explicit synthetic historical terms are required before allocating.
 INSERT INTO finance.order_commission_terms(order_id,commission_bps,source)
 VALUES (9290101,400,'preview_configured');
 ASSERT EXISTS (SELECT FROM finance.operator_unsettled_orders WHERE order_id=9290101);
 ASSERT finance.settle_order_by_policy(customer,9290101)=-2;
 ASSERT finance.settle_completed_order(operator,store_id,9290101,500)=-1;
 -- Inconsistent historical evidence must not authorize a posting.
 UPDATE finance.journal_entries SET currency='USD'
 WHERE id=(SELECT handover_entry_id FROM finance.cod_custody WHERE order_id=9290101);
 ASSERT finance.settle_order_by_policy(operator,9290101)=-1;
 UPDATE finance.journal_entries SET currency='YER'
 WHERE id=(SELECT handover_entry_id FROM finance.cod_custody WHERE order_id=9290101);
 ASSERT finance.settle_order_by_policy(operator,9290101)>0;
 -- The current schema also projects verified qualification evidence.
 IF to_regprocedure('commerce.customer_order_qualification(uuid)') IS NOT NULL THEN
   ASSERT commerce.customer_order_qualification(customer)='{"verifiedSuccessfulOrderCount":1,"requiresReview":false}'::jsonb;
   UPDATE finance.journal_entries SET currency='USD'
   WHERE id=(SELECT handover_entry_id FROM finance.cod_custody WHERE order_id=9290101);
   ASSERT commerce.customer_order_qualification(customer)='{"verifiedSuccessfulOrderCount":0,"requiresReview":true}'::jsonb;
   UPDATE finance.journal_entries SET currency='YER'
   WHERE id=(SELECT handover_entry_id FROM finance.cod_custody WHERE order_id=9290101);
 END IF;
 ASSERT finance.settle_order_by_policy(operator,9290101)=
   (SELECT id FROM finance.journal_entries WHERE idempotency_key='order_settle:9290101');
 ASSERT finance.settle_completed_order(operator,store_id,9290101,500)=-1;
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE provider_subject=customer AND id=9290101)='settled';
 ASSERT NOT EXISTS (SELECT FROM finance.operator_unsettled_orders WHERE order_id=9290101);
 ASSERT (SELECT sum(p.amount_minor) FROM finance.postings p JOIN finance.journal_entries e ON e.id=p.entry_id
         WHERE e.idempotency_key='order_settle:9290101')=0;
 ASSERT (SELECT a.balance_minor FROM finance.accounts a JOIN merchants.store_owners so ON so.merchant_id=a.owner_id
         WHERE so.store_id=fixture.store_id AND a.owner_type='merchant' AND a.account_kind='available' AND a.currency='YER')=2400;
 ASSERT (SELECT a.balance_minor FROM finance.accounts a
         WHERE a.owner_type='platform' AND a.account_kind='revenue' AND a.currency='YER')=revenue_before+100;
 -- A platform Captain must not use the legacy physical-handover path.
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,delivery_source)
 VALUES (9290102,'92901000-0000-4000-8000-000000000102',92901,store_id,'completed','YER',2000,'bthwani');
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES (9290102,92903,'delivered');
 ASSERT NOT EXISTS (SELECT FROM jsonb_array_elements(finance.list_captain_cod_custody(captain)->'pendingOrders') p WHERE (p->>'orderId')::bigint=9290102);
 ASSERT finance.record_cod_collection(captain,9290102,'92903000-0000-4000-8000-0000000000ac')='409'::jsonb;
 ASSERT NOT EXISTS (SELECT FROM finance.cod_custody WHERE order_id=9290102);
 ASSERT finance.settle_cod_handover(operator,9290102,'92904000-0000-4000-8000-0000000000bc')='404'::jsonb;
 -- Historical platform receipts remain available and replay without new entries.
 UPDATE commerce.orders SET delivery_source='bthwani' WHERE id=9290101;
 ASSERT finance.record_cod_collection(captain,9290101,'92903000-0000-4000-8000-0000000000aa')->>'status'='handed_over';
 ASSERT finance.settle_cod_handover(operator,9290101,'92904000-0000-4000-8000-0000000000bb')->>'status'='handed_over';
 ASSERT EXISTS (SELECT FROM jsonb_array_elements(finance.list_captain_cod_custody(captain)->'records') r WHERE (r->>'orderId')::bigint=9290101);
 ASSERT (SELECT count(*) FROM finance.journal_entries WHERE reference_id=9290101 AND reference_type IN ('cod_collect','cod_handover'))=2;

END;
$$;
ROLLBACK;
