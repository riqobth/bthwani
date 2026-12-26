\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8981),(8982);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89810000-0000-4000-8000-000000000001',8981),
 ('89820000-0000-4000-8000-000000000001',8982);
INSERT INTO operators.operators(id,person_id,state) VALUES (8981,8981,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8982,8982,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE fixture_category bigint; category_product jsonb; op uuid:='89810000-0000-4000-8000-000000000001';
 owner_id uuid:='89820000-0000-4000-8000-000000000001';
 city bigint; area bigint; a bigint; b bigint; variant bigint; variant2 bigint; ai bigint; bi bigint; ai2 bigint; bi2 bigint; result jsonb;
BEGIN
 fixture_category:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
  'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint;
 ASSERT fixture_category>0;
 city:=geography.create_city(op,'YE','مدينة المقارنة');
 area:=geography.create_service_area(op,city,'منطقة المقارنة');
 a:=merchants.create_draft(owner_id,'89820000-0000-4000-8000-000000000002','متجر أول');
 b:=merchants.create_draft(owner_id,'89820000-0000-4000-8000-000000000003','متجر ثان');
 ASSERT merchants.save_categorized_draft(owner_id,a,1,'متجر أول','مدينة المقارنة','شارع الاختبار',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.save_categorized_draft(owner_id,b,1,'متجر ثان','مدينة المقارنة','شارع الاختبار',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,a,2,'publish','')=3;
 ASSERT merchants.review_submission(op,b,2,'publish','')=3;
 ASSERT merchants.set_store_availability(owner_id,a,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 ASSERT merchants.set_store_availability(owner_id,b,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 category_product:=catalog.save_shared_product(op,0,0,'صنف المقارنة','','قطعة','{}','00000000000017');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 variant:=(category_product->>'variantId')::bigint;
 ai:=(catalog.create_shared_catalogue_offer(owner_id,a,variant,'89820000-0000-4000-8000-000000000004','قطعة',500,'YER',10,true)->>'itemId')::bigint;
 bi:=(catalog.create_shared_catalogue_offer(owner_id,b,variant,'89820000-0000-4000-8000-000000000005','قطعة',400,'YER',10,true)->>'itemId')::bigint;
 ASSERT catalog.marketplace_basket_comparison(a,ARRAY[ai],0)='404'::jsonb;
 ASSERT merchants.set_marketplace_consent(owner_id,a,1,true)=2;
 result:=catalog.marketplace_basket_comparison(a,ARRAY[ai],0);
 ASSERT jsonb_array_length(result->'matches')=0;
 ASSERT merchants.set_marketplace_consent(owner_id,b,1,true)=2;
 result:=catalog.marketplace_basket_comparison(a,ARRAY[ai],0);
 ASSERT jsonb_array_length(result->'matches')=1;
 ASSERT (result->'matches'->0->>'storeId')::bigint=b;
 ASSERT (result->'matches'->0->'items'->0->>'sourceId')::bigint=ai;
 ASSERT (result->'matches'->0->'items'->0->'offer'->>'id')::bigint=bi;
 ASSERT (result->'matches'->0->'items'->0->'offer'->>'priceMinor')::bigint=400;
 category_product:=catalog.save_shared_product(op,0,0,'صنف ثان للمقارنة','','قطعة','{}','00000000000024');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 variant2:=(category_product->>'variantId')::bigint;
 ai2:=(catalog.create_shared_catalogue_offer(owner_id,a,variant2,'89820000-0000-4000-8000-000000000006','قطعة',300,'YER',10,true)->>'itemId')::bigint;
 ASSERT catalog.marketplace_basket_comparison(a,ARRAY[ai,ai2],0)->'matches'='[]'::jsonb;
 bi2:=(catalog.create_shared_catalogue_offer(owner_id,b,variant2,'89820000-0000-4000-8000-000000000007','قطعة',250,'YER',10,true)->>'itemId')::bigint;
 result:=catalog.marketplace_basket_comparison(a,ARRAY[ai2,ai],0);
 ASSERT jsonb_array_length(result->'source')=2;
 ASSERT jsonb_array_length(result->'matches'->0->'items')=2;
 ASSERT (result->'matches'->0->>'storeName')='متجر ثان';
 ASSERT (result->'matches'->0->'items'->1->'offer'->>'id')::bigint=bi2;
 ASSERT jsonb_array_length(catalog.marketplace_basket_comparison(a,ARRAY[ai],b)->'matches')=0;
 ASSERT catalog.marketplace_basket_comparison(a,ARRAY[ai,ai],0)='400'::jsonb;
 ASSERT catalog.marketplace_basket_comparison(a,ARRAY[bi],0)='409'::jsonb;
 ASSERT merchants.set_marketplace_consent(owner_id,b,2,false)=3;
 ASSERT jsonb_array_length(catalog.marketplace_basket_comparison(a,ARRAY[ai],0)->'matches')=0;
 ASSERT merchants.set_marketplace_consent(owner_id,a,2,false)=3;
 ASSERT catalog.marketplace_basket_comparison(a,ARRAY[ai],0)='404'::jsonb;
END;
$$;
ROLLBACK;
