\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
-- Synthetic actors, terms and funding only. Nothing is committed.
INSERT INTO identity.people(id) VALUES (94001),(94002),(94003),(94004),(94005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('94001000-0000-4000-8000-000000000001',94001),
 ('94002000-0000-4000-8000-000000000001',94002),
 ('94003000-0000-4000-8000-000000000001',94003),
 ('94004000-0000-4000-8000-000000000001',94004),
 ('94005000-0000-4000-8000-000000000001',94005);
INSERT INTO operators.operators(id,person_id,state) VALUES (94001,94001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (94002,94002,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until)
VALUES (94004,true,now()+interval '1 hour'),(94005,true,now()+interval '1 hour');
DO $$
DECLARE
 op uuid:='94001000-0000-4000-8000-000000000001';
 merchant uuid:='94002000-0000-4000-8000-000000000001';
 customer uuid:='94003000-0000-4000-8000-000000000001';
 captain uuid:='94004000-0000-4000-8000-000000000001';
 other uuid:='94005000-0000-4000-8000-000000000001';
 version uuid:='94000000-0000-4000-8000-000000000001';
 city bigint; area bigint; store bigint; item bigint; first_order bigint; second_order bigint;
 acc bigint; clearing bigint; entry bigint; rev bigint; receipt jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة اختبار اختيار النقد');
 area:=geography.create_service_area(op,city,'منطقة اختيار النقد');
 store:=merchants.create_draft(merchant,'94002000-0000-4000-8000-000000000002','متجر الاختبار النقدي');
 ASSERT merchants.save_draft(merchant,store,1,'متجر الاختبار النقدي','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,'94002000-0000-4000-8000-000000000003','صنف','علبة',500,'YER',10,true);
 ASSERT finance.customer_checkout_cash_available(store,'YER')=false;
 ASSERT finance.customer_checkout_cash_available(store+999999,'YER') IS NULL;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(version,store,'YER',400,'order_total','platform','cash','truncate_minor',
        tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES(version,94002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(version,94002,94001,gen_random_uuid());
 ASSERT finance.customer_checkout_cash_available(store,'YER')=false;
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,94001,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 ASSERT finance.customer_checkout_cash_available(store,'YER')=true;
 ASSERT finance.customer_checkout_cash_available(store,'USD')=false;
 first_order:=commerce.create_order_with_tender(customer,store,'94003000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash');
 ASSERT first_order>0;
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE id=first_order)='cash_due';
 ASSERT finance.hold_order_payment(customer,first_order,gen_random_uuid())=-1;
 item:=catalog.create_item(merchant,store,'94002000-0000-4000-8000-000000000004','صنف مجاني','علبة',0,'YER',10,true);
 second_order:=commerce.create_order_with_tender(customer,store,'94003000-0000-4000-8000-000000000012',
   ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT second_order>0;
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE id=second_order)='not_required';
 ASSERT NOT EXISTS (SELECT FROM finance.order_tenders WHERE order_id=second_order);
 UPDATE merchants.merchants SET state='suspended' WHERE id=94002;
 ASSERT finance.customer_checkout_cash_available(store,'YER') IS NULL;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT has_function_privilege('finance.customer_checkout_cash_available(bigint,text)','EXECUTE');
 ASSERT NOT has_table_privilege('finance.store_agreement_versions','SELECT');
END;
$$;
ROLLBACK;
