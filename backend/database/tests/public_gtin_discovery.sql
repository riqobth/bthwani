\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (8991),(8992);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89910000-0000-4000-8000-000000000001',8991),
 ('89920000-0000-4000-8000-000000000001',8992);
INSERT INTO operators.operators(id,person_id,state) VALUES (8991,8991,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8992,8992,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid := '89910000-0000-4000-8000-000000000001';
 merch uuid := '89920000-0000-4000-8000-000000000001';
 city bigint;
 area bigint;
 store bigint;
 draft bigint;
 item bigint;
 hidden bigint;
BEGIN
 city:=geography.create_city(op,'YE','مدينة الباركود');
 area:=geography.create_service_area(op,city,'منطقة الباركود');
 store:=merchants.create_draft(merch,'89920000-0000-4000-8000-000000000002','متجر الباركود');
 ASSERT merchants.save_draft(merch,store,1,'متجر الباركود','مدينة الباركود','شارع الاختبار','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merch,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 item:=catalog.create_item(merch,store,'89920000-0000-4000-8000-000000000003','صنف منشور','قطعة',500,'YER',10,true);
 ASSERT catalog.set_owner_gtin(merch,store,item,'','00000000000017')=200;
 ASSERT jsonb_array_length(catalog.public_gtin_catalogue(store,'00000000000017',false))=1;
 ASSERT (catalog.public_gtin_catalogue(store,'00000000000017',false)->0->>'id')::bigint=item;
 ASSERT catalog.public_gtin_catalogue(store+1,'00000000000017',false)='[]'::jsonb;
 ASSERT catalog.public_gtin_catalogue(store,'00000000000018',true)='[]'::jsonb;
 ASSERT catalog.public_gtin_catalogue(store,'00000000000017',true)->0 =
   (SELECT value FROM jsonb_array_elements(catalog.public_catalogue_with_pickup(store))
    WHERE (value->>'id')::bigint=item);
 hidden:=catalog.create_item(merch,store,'89920000-0000-4000-8000-000000000004','صنف مخفي','قطعة',500,'YER',2,false);
 ASSERT catalog.set_owner_gtin(merch,store,hidden,'','00000000000024')=200;
 ASSERT catalog.public_gtin_catalogue(store,'00000000000024',true)='[]'::jsonb;
 draft:=merchants.create_draft(merch,'89920000-0000-4000-8000-000000000005','متجر مسودة');
 hidden:=catalog.create_item(merch,draft,'89920000-0000-4000-8000-000000000006','صنف مسودة','قطعة',500,'YER',2,true);
 ASSERT catalog.set_owner_gtin(merch,draft,hidden,'','00000000000017')=200;
 ASSERT catalog.public_gtin_catalogue(draft,'00000000000017',true)='[]'::jsonb;
 ASSERT merchants.save_draft(merch,draft,1,'متجر مسودة','مدينة الباركود','شارع الاختبار','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,draft,2,'publish_direct','')=3;
 ASSERT merchants.set_store_availability(merch,draft,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 ASSERT NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=draft);
 ASSERT (catalog.public_gtin_catalogue(draft,'00000000000017',true)->0->>'id')::bigint=hidden;
 ASSERT (catalog.public_catalogue_with_pickup(draft)->0->>'id')::bigint=hidden;
END;
$$;
ROLLBACK;
