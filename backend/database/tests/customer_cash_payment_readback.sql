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
DECLARE
 customer uuid:='92901000-0000-4000-8000-000000000001';
 merchant uuid:='92902000-0000-4000-8000-000000000001';
 captain uuid:='92903000-0000-4000-8000-000000000001';
 operator uuid:='92904000-0000-4000-8000-000000000001';
 store_id bigint;
BEGIN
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
END;
$$;
ROLLBACK;
