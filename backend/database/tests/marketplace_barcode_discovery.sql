\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8991),(8992);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89910000-0000-4000-8000-000000000001',8991),
 ('89920000-0000-4000-8000-000000000001',8992);
INSERT INTO operators.operators(id,person_id,state) VALUES (8991,8991,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8992,8992,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE fixture_category bigint; category_product jsonb;
 op uuid:='89910000-0000-4000-8000-000000000001';
 owner_id uuid:='89920000-0000-4000-8000-000000000001';
 city bigint; area bigint; store bigint; variant bigint; item bigint;
BEGIN
 fixture_category:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
  'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint;
 ASSERT fixture_category>0;
 city:=geography.create_city(op,'YE','مدينة الباركود');
 area:=geography.create_service_area(op,city,'منطقة الباركود');
 store:=merchants.create_draft(owner_id,'89920000-0000-4000-8000-000000000002','متجر الباركود');
 ASSERT merchants.save_categorized_draft(owner_id,store,1,'متجر الباركود','مدينة الباركود','شارع الاختبار',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(owner_id,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 category_product:=catalog.save_shared_product(op,0,0,'صنف الباركود','','قطعة','{}','00000000000017');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 variant:=(category_product->>'variantId')::bigint;
 item:=(catalog.create_shared_catalogue_offer(owner_id,store,variant,'89920000-0000-4000-8000-000000000004','قطعة',500,'YER',10,true)->>'itemId')::bigint;
 ASSERT catalog.marketplace_barcode_offers('00000000000017',0)='[]'::jsonb;
 ASSERT merchants.set_marketplace_consent(owner_id,store,1,true)=2;
 ASSERT jsonb_array_length(catalog.marketplace_barcode_offers('00000000000017',0))=1;
 ASSERT (catalog.marketplace_barcode_offers('00000000000017',0)->0->>'id')::bigint=item;
 ASSERT catalog.marketplace_barcode_offers('00000000000017',item)='[]'::jsonb;
 ASSERT catalog.marketplace_barcode_offers('00000000000018',0)='[]'::jsonb;
 ASSERT merchants.set_marketplace_consent(owner_id,store,2,false)=3;
 ASSERT catalog.marketplace_barcode_offers('00000000000017',0)='[]'::jsonb;
END;
$$;
ROLLBACK;
