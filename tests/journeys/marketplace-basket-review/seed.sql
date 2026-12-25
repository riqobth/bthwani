-- Synthetic local profile only.
\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE merchant uuid; op uuid; city bigint; area bigint; a bigint; b bigint; v1 bigint; v2 bigint; v3 bigint;
BEGIN
 SELECT l.provider_subject INTO STRICT merchant FROM merchants.merchants m
  JOIN identity.identity_links l ON l.person_id=m.person_id WHERE m.state='active';
 IF NOT EXISTS(SELECT FROM identity.people WHERE id=7101) THEN RAISE EXCEPTION 'Start the isolated delivery demo first'; END IF;
 IF EXISTS(SELECT FROM merchants.stores WHERE name='متجر مقارنة السلة الأول') THEN RETURN; END IF;
 -- The delivery demo's Operator is suspended. Create a separate synthetic
 -- catalogue reviewer without changing the demo account's state.
 INSERT INTO identity.people(id) VALUES(8973);
 INSERT INTO identity.identity_links(provider_subject,person_id)
  VALUES('89730000-0000-4000-8000-000000000001',8973);
 INSERT INTO operators.operators(id,person_id,state) VALUES(8973,8973,'active');
 op:='89730000-0000-4000-8000-000000000001';
 city:=geography.create_city(op,'YE','مدينة مقارنة السلة');
 area:=geography.create_service_area(op,city,'منطقة مقارنة السلة');
 a:=merchants.create_draft(merchant,gen_random_uuid(),'متجر مقارنة السلة الأول');
 b:=merchants.create_draft(merchant,gen_random_uuid(),'متجر مقارنة السلة الثاني');
 ASSERT merchants.save_draft(merchant,a,1,'متجر مقارنة السلة الأول','مدينة مقارنة السلة','شارع الاختبار','مخبز','submitted')=2;
 ASSERT merchants.save_draft(merchant,b,1,'متجر مقارنة السلة الثاني','مدينة مقارنة السلة','شارع الاختبار','مخبز','submitted')=2;
 ASSERT merchants.review_submission(op,a,2,'publish','')=3;
 ASSERT merchants.review_submission(op,b,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,a,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 ASSERT merchants.set_store_availability(merchant,b,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 ASSERT merchants.set_marketplace_consent(merchant,a,1,true)=2;
 ASSERT merchants.set_marketplace_consent(merchant,b,1,true)=2;
 v1:=(catalog.save_shared_product(op,0,0,'خبز المقارنة','','رغيف','{}','00000000000017')->>'variantId')::bigint;
 v2:=(catalog.save_shared_product(op,0,0,'حليب المقارنة','','زجاجة','{}','00000000000024')->>'variantId')::bigint;
 v3:=(catalog.save_shared_product(op,0,0,'تمر بلا باركود','','علبة','{}','')->>'variantId')::bigint;
 PERFORM catalog.create_shared_catalogue_offer(merchant,a,v1,gen_random_uuid(),'رغيف',100,'YER',10,true);
 PERFORM catalog.create_shared_catalogue_offer(merchant,a,v2,gen_random_uuid(),'زجاجة',300,'YER',10,true);
 PERFORM catalog.create_shared_catalogue_offer(merchant,a,v3,gen_random_uuid(),'علبة',200,'YER',10,true);
 PERFORM catalog.create_shared_catalogue_offer(merchant,b,v1,gen_random_uuid(),'رغيف',80,'YER',10,true);
END $$;
COMMIT;
