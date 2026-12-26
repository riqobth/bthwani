-- Checkout readiness and capture use one effective-time decision. All writes roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people VALUES (98401),(98402),(98403),(98404);
INSERT INTO identity.identity_links
SELECT lpad(id::text,32,'0')::uuid,id FROM identity.people WHERE id BETWEEN 98401 AND 98404;
INSERT INTO operators.operators VALUES (98403,98403,'active');
INSERT INTO merchants.merchants VALUES (98402,98402,'active');
DO $$
DECLARE
 customer uuid:=lpad('98401',32,'0')::uuid;
 merchant uuid:=lpad('98402',32,'0')::uuid;
 op uuid:=lpad('98403',32,'0')::uuid;
 other uuid:=lpad('98404',32,'0')::uuid;
 city bigint; area bigint; store bigint; draft bigint; item bigint; usd_item bigint;
 legacy_order bigint; active_order bigint; rejected_order bigint; old_terms jsonb;
 active_wallet uuid:=gen_random_uuid(); active_cash uuid:=gen_random_uuid();
 future_cash uuid:=gen_random_uuid(); expired_wallet uuid:=gen_random_uuid();
 unactivated uuid:=gen_random_uuid(); current_usd uuid:=gen_random_uuid();
BEGIN
 city:=geography.create_city(op,'YE','Agreement readiness city');
 area:=geography.create_service_area(op,city,'Agreement readiness area');
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Agreement readiness');
 draft:=merchants.create_draft(merchant,gen_random_uuid(),'Unpublished readiness');
 ASSERT merchants.save_categorized_draft(merchant,store,1,'Agreement readiness','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'YER item','piece',100,'YER',20,true);
 usd_item:=catalog.create_item(merchant,store,gen_random_uuid(),'USD item','piece',100,'USD',20,true);
 ASSERT finance.customer_checkout_payment_readiness(store,'YER')='wallet';
 ASSERT finance.customer_checkout_payment_readiness(draft,'YER') IS NULL;
 ASSERT finance.customer_checkout_payment_readiness(-1,'YER') IS NULL;
 ASSERT finance.customer_checkout_payment_readiness(store,'yer') IS NULL;
 ASSERT finance.merchant_store_payment_readiness(other,store) IS NULL;
 ASSERT finance.merchant_store_payment_readiness(merchant,draft) IS NULL;
 ASSERT finance.merchant_store_payment_readiness(merchant,store)->'gapCurrencies'='[]'::jsonb;
 legacy_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT legacy_order>0;
 SELECT to_jsonb(t) INTO old_terms FROM finance.order_commission_terms t WHERE order_id=legacy_order;
 ASSERT old_terms->>'source' IN ('preview_default','preview_configured');

 INSERT INTO finance.store_agreement_versions
  (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES
  (active_wallet,store,'YER',500,'order_total','platform','wallet','truncate_minor',tstzrange(now()-interval '1 day',now()+interval '1 day','[)'),'synthetic_preview'),
  (active_cash,store,'EUR',600,'order_total','platform','cash','truncate_minor',tstzrange(now()-interval '1 day',now()+interval '1 day','[)'),'synthetic_preview'),
  (future_cash,store,'USD',700,'order_total','platform','cash','truncate_minor',tstzrange(now()+interval '1 day',now()+interval '2 days','[)'),'synthetic_preview'),
  (expired_wallet,store,'SAR',800,'order_total','platform','wallet','truncate_minor',tstzrange(now()-interval '2 days',now()-interval '1 day','[)'),'synthetic_preview'),
  (unactivated,store,'GBP',900,'order_total','platform','cash','truncate_minor',tstzrange(now()+interval '1 day',now()+interval '2 days','[)'),'synthetic_preview'),
  (current_usd,store,'USD',700,'order_total','platform','cash','truncate_minor',tstzrange(now()-interval '1 day',now()+interval '1 day','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
 SELECT id,98402,gen_random_uuid() FROM finance.store_agreement_versions WHERE store_id=store;
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 SELECT c.version_id,c.person_id,98403,gen_random_uuid() FROM finance.agreement_consents c
 JOIN finance.store_agreement_versions v ON v.id=c.version_id WHERE v.store_id=store;
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,98403,gen_random_uuid()
 FROM finance.store_agreement_versions WHERE id IN (active_wallet,active_cash,future_cash,expired_wallet);

 ASSERT finance.customer_checkout_payment_readiness(store,'YER')='wallet';
 ASSERT finance.customer_checkout_payment_readiness(store,'EUR')='cash';
 ASSERT finance.customer_checkout_payment_readiness(store,'USD')='agreement_gap';
 ASSERT finance.customer_checkout_payment_readiness(store,'SAR')='agreement_gap';
 ASSERT finance.customer_checkout_payment_readiness(store,'GBP')='wallet',
   'Unscheduled drafts do not change legacy checkout';
 ASSERT finance.customer_checkout_cash_available(store,'USD') IS NULL;
 ASSERT finance.customer_checkout_cash_available(store,'EUR') IS TRUE;
 ASSERT finance.customer_checkout_cash_available(store,'GBP') IS FALSE;
 ASSERT finance.merchant_store_payment_readiness(merchant,store)=
   jsonb_build_object('storeId',store,'gapCurrencies',jsonb_build_array('SAR','USD'));
 ASSERT finance.merchant_store_payment_readiness(other,store) IS NULL;
 ASSERT finance.merchant_store_payment_readiness(merchant,draft) IS NULL;
 ASSERT (SELECT payment_mode FROM finance.checkout_agreement_at(store,'USD',now()+interval '1 day'))='cash';
 ASSERT (SELECT payment_mode FROM finance.checkout_agreement_at(store,'USD',now()+interval '2 days')) IS NULL;

 active_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT active_order>0;
 ASSERT (SELECT agreement_version_id FROM finance.order_commission_terms WHERE order_id=active_order)=active_wallet;
 rejected_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[usd_item],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT rejected_order=-3, 'A gap blocks even pickup before a payment is taken';
 ASSERT NOT EXISTS (SELECT FROM commerce.orders WHERE id=rejected_order);
 ASSERT (SELECT to_jsonb(t) FROM finance.order_commission_terms t WHERE order_id=legacy_order)=old_terms;

 -- Scheduling a currently effective nonoverlapping version opens checkout.
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,98403,gen_random_uuid()
 FROM finance.store_agreement_versions WHERE id=current_usd;
 ASSERT finance.customer_checkout_payment_readiness(store,'USD')='cash';
 ASSERT finance.merchant_store_payment_readiness(merchant,store)->'gapCurrencies'=jsonb_build_array('SAR');
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE store_id=store AND person_id=98402;
 ASSERT EXISTS (SELECT FROM identity.store_access_grants
   WHERE store_id=draft AND person_id=98402 AND revoked_at IS NULL),
   'Another Store grant remains active during the revocation check';
 ASSERT finance.merchant_store_payment_readiness(merchant,store) IS NULL;
 UPDATE identity.store_access_grants SET revoked_at=NULL WHERE store_id=store AND person_id=98402;
 ASSERT finance.merchant_store_payment_readiness(merchant,store) IS NOT NULL;
 UPDATE merchants.merchants SET state='suspended' WHERE id=98402;
 ASSERT finance.merchant_store_payment_readiness(merchant,store) IS NULL;
 ASSERT (SELECT to_jsonb(t) FROM finance.order_commission_terms t WHERE order_id=legacy_order)=old_terms;
 ASSERT (SELECT agreement_version_id FROM finance.order_commission_terms WHERE order_id=active_order)=active_wallet;
END;
$$;
DO $$ BEGIN
 ASSERT NOT has_function_privilege('scope_runtime','finance.checkout_agreement_at(bigint,text,timestamptz)','EXECUTE');
END $$;
ROLLBACK;
