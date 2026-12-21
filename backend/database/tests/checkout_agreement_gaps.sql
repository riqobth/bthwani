\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
-- Synthetic actors, terms and funding only. Nothing is committed.
INSERT INTO identity.people(id) VALUES (96001),(96002),(96003),(96004),(96005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96001000-0000-4000-8000-000000000001',96001),
 ('96002000-0000-4000-8000-000000000001',96002),
 ('96003000-0000-4000-8000-000000000001',96003),
 ('96004000-0000-4000-8000-000000000001',96004),
 ('96005000-0000-4000-8000-000000000001',96005);
INSERT INTO operators.operators(id,person_id,state) VALUES (96001,96001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96002,96002,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until)
VALUES (96004,true,now()+interval '1 hour'),(96005,true,now()+interval '1 hour');
DO $$
DECLARE
 op uuid:='96001000-0000-4000-8000-000000000001';
 merchant uuid:='96002000-0000-4000-8000-000000000001';
 customer uuid:='96003000-0000-4000-8000-000000000001';
 captain uuid:='96004000-0000-4000-8000-000000000001';
 other uuid:='96005000-0000-4000-8000-000000000001';
 version uuid:='96000000-0000-4000-8000-000000000001';
 city bigint; area bigint; store bigint; item bigint; curr text; mode text; period tstzrange;
 acc bigint; clearing bigint; entry bigint; rev bigint; receipt jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة اختبار فجوات الاتفاق');
 area:=geography.create_service_area(op,city,'منطقة فجوات الاتفاق');
 store:=merchants.create_draft(merchant,'96002000-0000-4000-8000-000000000002','متجر الاختبار النقدي');
 ASSERT merchants.save_draft(merchant,store,1,'متجر الاختبار النقدي','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,'96002000-0000-4000-8000-000000000003','صنف','علبة',500,'YER',10,true);
 ASSERT finance.customer_checkout_cash_available(store,'YER')=false;
 FOR curr,mode,period IN SELECT * FROM (VALUES
   ('YER','cash',tstzrange(now()+interval '1 day',now()+interval '2 days','[)')),
   ('USD','cash',tstzrange(now()-interval '2 days',now()-interval '1 day','[)')),
   ('EUR','wallet',tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)')),
   ('SAR','cash',tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'))
 ) AS terms(currency,mode,effective) LOOP
  version:=gen_random_uuid();
  INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
   VALUES(version,store,curr,400,'order_total','platform',mode,'truncate_minor',period,'synthetic_preview');
  INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES(version,96002,gen_random_uuid());
  INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
   VALUES(version,96002,96001,gen_random_uuid());
  INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
   SELECT id,store_id,currency,effective,96001,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 END LOOP;
 ASSERT finance.customer_checkout_cash_available(store,'YER') IS NULL;
 ASSERT finance.customer_checkout_cash_available(store,'USD') IS NULL;
 ASSERT finance.customer_checkout_cash_available(store,'EUR')=false;
 ASSERT finance.customer_checkout_cash_available(store,'SAR')=true;
 ASSERT finance.customer_checkout_cash_available(store,'GBP')=false;
 ASSERT commerce.create_order_with_tender(customer,store,'96003000-0000-4000-8000-000000000011',
  ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet')=-3;
 item:=catalog.create_item(merchant,store,'96002000-0000-4000-8000-000000000004','صنف مجاني','علبة',0,'YER',10,true);
 ASSERT commerce.create_order_with_tender(customer,store,'96003000-0000-4000-8000-000000000012',
  ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet')=-3;
 ASSERT NOT EXISTS (SELECT FROM commerce.orders WHERE request_id IN (
  '96003000-0000-4000-8000-000000000011','96003000-0000-4000-8000-000000000012'));
END;
$$;
ROLLBACK;
