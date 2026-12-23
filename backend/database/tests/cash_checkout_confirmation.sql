\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?cash_confirmation_concurrency}
SET LOCAL bthwani.cash_confirmation_concurrency='on';
\endif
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
 wallet_store bigint; wallet_item bigint; oid bigint;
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
 ASSERT commerce.create_order_with_tender(customer,store,'94003000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash')=-5;
 ASSERT NOT EXISTS (SELECT FROM commerce.orders WHERE request_id='94003000-0000-4000-8000-000000000011');
 first_order:=commerce.create_order_with_tender(customer,store,'94003000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true);
 ASSERT first_order>0;
 ASSERT (SELECT required_at_creation FROM commerce.cash_order_confirmations WHERE order_id=first_order);
 ASSERT commerce.create_order_with_tender(customer,store,'94003000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true)=first_order;
 ASSERT (SELECT count(*) FROM commerce.cash_order_confirmations WHERE order_id=first_order)=1;
 ASSERT NOT has_function_privilege('scope_runtime','commerce.create_order_with_tender_internal(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text)','EXECUTE');
 ASSERT NOT EXISTS (
   SELECT FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='commerce' AND p.proname IN ('create_order','create_order_on_stock',
     'create_order_with_coupon','create_order_with_delivery_source','create_order_with_pickup')
     AND has_function_privilege('scope_runtime',p.oid,'EXECUTE')
 );
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE id=first_order)='cash_due';
 ASSERT finance.hold_order_payment(customer,first_order,gen_random_uuid())=-1;
 item:=catalog.create_item(merchant,store,'94002000-0000-4000-8000-000000000004','صنف مجاني','علبة',0,'YER',10,true);
 second_order:=commerce.create_order_with_tender(customer,store,'94003000-0000-4000-8000-000000000012',
   ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT second_order>0;
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE id=second_order)='not_required';
 ASSERT NOT EXISTS (SELECT FROM finance.order_tenders WHERE order_id=second_order);
 -- Completed orders count only after Finance has verified settlement.
 wallet_store:=merchants.create_draft(merchant,gen_random_uuid(),'Wallet qualification store');
 ASSERT merchants.save_draft(merchant,wallet_store,1,'Wallet qualification store','City','Street','Food','submitted')=2;
 ASSERT merchants.review_submission(op,wallet_store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,wallet_store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 wallet_item:=catalog.create_item(merchant,wallet_store,gen_random_uuid(),'Wallet item','piece',100,'YER',10,true);
 ASSERT finance.credit_customer_wallet(op,94003,gen_random_uuid(),5000,'YER')>0;
 FOR i IN 1..3 LOOP
   oid:=commerce.create_order_with_tender(customer,wallet_store,gen_random_uuid(),ARRAY[wallet_item],ARRAY[1],
     'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
   ASSERT oid>0 AND finance.hold_order_payment(customer,oid,gen_random_uuid())>0;
   ASSERT commerce.transition_store_order(merchant,wallet_store,oid,1,'accept')=2;
   ASSERT commerce.transition_store_order(merchant,wallet_store,oid,2,'mark_ready')=3;
   ASSERT commerce.transition_store_order(merchant,wallet_store,oid,3,'complete')=4;
   ASSERT (commerce.customer_order_qualification(customer)->>'verifiedSuccessfulOrderCount')::integer=i-1;
   ASSERT finance.settle_completed_order(merchant,wallet_store,oid,500)>0;
 END LOOP;
 ASSERT (commerce.customer_order_qualification(customer)->>'verifiedSuccessfulOrderCount')::integer=3;
 -- The original paid item was replaced in the local variable by the free item.
 SELECT item_id INTO item FROM commerce.order_items WHERE order_id=first_order LIMIT 1;
 oid:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
   'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash');
 ASSERT oid>0 AND NOT EXISTS (SELECT FROM commerce.cash_order_confirmations WHERE order_id=oid);
 ASSERT commerce.create_order_with_tender(customer,store,'94003000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true)=first_order;
 ASSERT (SELECT required_at_creation FROM commerce.cash_order_confirmations WHERE order_id=first_order);

 IF current_setting('bthwani.cash_confirmation_concurrency',true) IS DISTINCT FROM 'on' THEN
   UPDATE merchants.merchants SET state='suspended' WHERE id=94002;
   ASSERT finance.customer_checkout_cash_available(store,'YER') IS NULL;
 END IF;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT has_function_privilege('finance.customer_checkout_cash_available(bigint,text)','EXECUTE');
 ASSERT NOT has_table_privilege('finance.store_agreement_versions','SELECT');
END;
$$;
\if :{?cash_confirmation_concurrency}
COMMIT;
\else
ROLLBACK;
\endif
