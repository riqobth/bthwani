\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8971),(8972);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89710000-0000-4000-8000-000000000001',8971),
 ('89720000-0000-4000-8000-000000000001',8972);
INSERT INTO operators.operators(id,person_id,state) VALUES (8971,8971,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8972,8972,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE fixture_category bigint; category_product jsonb; op uuid:='89710000-0000-4000-8000-000000000001';
 owner_id uuid:='89720000-0000-4000-8000-000000000001';
 city bigint; area bigint; a bigint; b bigint; v1 bigint; v2 bigint; v3 bigint;
 a1 bigint; a2 bigint; a3 bigint; b1 bigint; b2 bigint;
 result jsonb; lines jsonb;
BEGIN
 fixture_category:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,jsonb_build_object('nameAr','اختبار التصنيف '||gen_random_uuid()::text,'nameEn','','aliases','[]'::jsonb,
  'active',true,'parentId',NULL,'sortOrder',0,'icon','grid'))->>'id')::bigint;
 ASSERT fixture_category>0;
 city:=geography.create_city(op,'YE','مدينة مراجعة السلة');
 area:=geography.create_service_area(op,city,'منطقة مراجعة السلة');
 a:=merchants.create_draft(owner_id,'89720000-0000-4000-8000-000000000002','متجر السلة الأول');
 b:=merchants.create_draft(owner_id,'89720000-0000-4000-8000-000000000003','متجر السلة الثاني');
 ASSERT merchants.save_categorized_draft(owner_id,a,1,'متجر السلة الأول','مدينة مراجعة السلة','شارع الاختبار',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.save_categorized_draft(owner_id,b,1,'متجر السلة الثاني','مدينة مراجعة السلة','شارع الاختبار',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,a,2,'publish','')=3;
 ASSERT merchants.review_submission(op,b,2,'publish','')=3;
 ASSERT merchants.set_store_availability(owner_id,a,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 ASSERT merchants.set_store_availability(owner_id,b,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 category_product:=catalog.save_shared_product(op,0,0,'الصنف الأول','','قطعة','{}','00000000000017');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 v1:=(category_product->>'variantId')::bigint;
 category_product:=catalog.save_shared_product(op,0,0,'الصنف الثاني','','قطعة','{}','00000000000024');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 v2:=(category_product->>'variantId')::bigint;
 category_product:=catalog.save_shared_product(op,0,0,'صنف بلا باركود','','قطعة','{}','');
 PERFORM catalog.assign_product_category(op,(category_product->>'productId')::bigint,1,fixture_category);
 v3:=(category_product->>'variantId')::bigint;
 a1:=(catalog.create_shared_catalogue_offer(owner_id,a,v1,'89720000-0000-4000-8000-000000000004','قطعة',500,'YER',10,true)->>'itemId')::bigint;
 a2:=(catalog.create_shared_catalogue_offer(owner_id,a,v2,'89720000-0000-4000-8000-000000000005','قطعة',300,'YER',10,true)->>'itemId')::bigint;
 a3:=(catalog.create_shared_catalogue_offer(owner_id,a,v3,'89720000-0000-4000-8000-000000000006','قطعة',100,'YER',10,true)->>'itemId')::bigint;
 b1:=(catalog.create_shared_catalogue_offer(owner_id,b,v1,'89720000-0000-4000-8000-000000000007','قطعة',400,'YER',1,true)->>'itemId')::bigint;
 ASSERT catalog.marketplace_basket_review(a,ARRAY[a1,a2],0)='404'::jsonb;
 ASSERT merchants.set_marketplace_consent(owner_id,a,1,true)=2;
 ASSERT catalog.marketplace_basket_review(a,ARRAY[a1,a2],0)->'matches'='[]'::jsonb;
 ASSERT merchants.set_marketplace_consent(owner_id,b,1,true)=2;
 result:=catalog.marketplace_basket_review(a,ARRAY[a1,a2,a3],0);
 ASSERT result->'unidentifiedSourceIds'=jsonb_build_array(a3);
 ASSERT jsonb_array_length(result->'matches')=1;
 lines:=result->'matches'->0->'items';
 ASSERT lines->0->>'status'='matched' AND (lines->0->'offer'->>'id')::bigint=b1;
 ASSERT lines->1->>'status'='missing' AND lines->1->'offer'='null'::jsonb;
 ASSERT lines->2->>'status'='unidentified' AND lines->2->'offer'='null'::jsonb;
 ASSERT result::text NOT LIKE '%00000000000017%';
 ASSERT catalog.marketplace_basket_comparison(a,ARRAY[a1,a2],0)->'matches'='[]'::jsonb;
 ASSERT catalog.marketplace_basket_comparison(a,ARRAY[a1,a3],0)='409'::jsonb;
 b2:=(catalog.create_shared_catalogue_offer(owner_id,b,v2,'89720000-0000-4000-8000-000000000008','قطعة',250,'YER',10,true)->>'itemId')::bigint;
 result:=catalog.marketplace_basket_review(a,ARRAY[a2,a1],0);
 ASSERT result->'matches'->0->'items'->0->>'status'='matched';
 ASSERT (result->'matches'->0->'items'->0->'offer'->>'id')::bigint=b2;
 ASSERT jsonb_array_length(catalog.marketplace_basket_comparison(a,ARRAY[a1,a2],0)->'matches')=1;
 ASSERT catalog.marketplace_basket_review(a,ARRAY[a1,a1],0)='400'::jsonb;
 ASSERT catalog.marketplace_basket_review(a,ARRAY[b1],0)='409'::jsonb;
 ASSERT catalog.marketplace_basket_review(a,ARRAY[a1],b)->'matches'='[]'::jsonb;
 PERFORM set_config('bthwani_test.basket_ids',jsonb_build_array(a,b,a1)::text,true);
 ASSERT merchants.set_marketplace_consent(owner_id,b,2,false)=3;
 ASSERT catalog.marketplace_basket_review(a,ARRAY[a1,a2],0)->'matches'='[]'::jsonb;
END;
$$;
RESET ROLE;
-- Current owner commands reject this historical private/shared collision.
DO $$
DECLARE ids jsonb:=current_setting('bthwani_test.basket_ids')::jsonb;
 a bigint:=(ids->>0)::bigint; b bigint:=(ids->>1)::bigint; a1 bigint:=(ids->>2)::bigint;
 private_a bigint; private_b bigint;
 owner_id uuid:='89720000-0000-4000-8000-000000000001'; result jsonb;
BEGIN
 private_a:=catalog.create_item(owner_id,a,gen_random_uuid(),'صنف قديم أول','قطعة',100,'YER',5,true);
 private_b:=catalog.create_item(owner_id,b,gen_random_uuid(),'صنف قديم ثان','قطعة',100,'YER',5,true);
 INSERT INTO catalog.sku_gtins(sku_id,store_id,gtin)
 SELECT sku_id,store_id,'00000000000017' FROM catalog.store_items WHERE id IN(private_a,private_b);
 ASSERT merchants.set_marketplace_consent(owner_id,b,3,true)=4;
 result:=catalog.marketplace_basket_review(a,ARRAY[a1],0);
 ASSERT result->'matches'->0->'items'->0->>'status'='ambiguous';
 ASSERT result->'matches'->0->'items'->0->'offer'='null'::jsonb;
 result:=catalog.marketplace_basket_review(a,ARRAY[a1,private_a],0);
 ASSERT jsonb_array_length(result->'unidentifiedSourceIds')=2;
 ASSERT result->'matches'='[]'::jsonb;
END;
$$;
ROLLBACK;
