\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8961),(8962);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89610000-0000-4000-8000-000000000001',8961),('89620000-0000-4000-8000-000000000001',8962);
INSERT INTO operators.operators(id,person_id,state) VALUES (8961,8961,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8962,8962,'active');
-- Historical Store identity, created before exercising the restricted runtime role.
SELECT merchants.create_draft('89620000-0000-4000-8000-000000000001','89620000-0000-4000-8000-000000000002','متجر اختبار') AS store \gset
SELECT catalog.create_item('89620000-0000-4000-8000-000000000001',:store,
 '89620000-0000-4000-8000-000000000003','منتج سابق','قطعة',100,'YER',5,true) AS item \gset
SELECT catalog.set_owner_gtin('89620000-0000-4000-8000-000000000001',:store,:item,'','00000000000017');
SELECT set_config('test.store', :'store',true),set_config('test.item', :'item',true);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE op uuid:='89610000-0000-4000-8000-000000000001';
 merchant uuid:='89620000-0000-4000-8000-000000000001';
 store bigint:=current_setting('test.store')::bigint; item bigint:=current_setting('test.item')::bigint;
 j jsonb; variant bigint; second_variant bigint; offer bigint; digest text; city bigint; area bigint; data bytea:=decode('ffd8ff00000000000000000000000000','hex');
BEGIN
 ASSERT NOT has_function_privilege(current_user,'catalog.create_item(uuid,bigint,uuid,text,text,bigint,text,integer,boolean)','EXECUTE');
 ASSERT NOT has_function_privilege(current_user,'catalog.set_owner_gtin(uuid,bigint,bigint,text,text)','EXECUTE');
 ASSERT NOT has_function_privilege(current_user,'catalog.set_owner_image(uuid,bigint,bigint,text,bytea)','EXECUTE');
 ASSERT catalog.operator_legacy_catalogue(merchant,0) IS NULL;
 j:=catalog.operator_legacy_catalogue(op,0);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(j) x WHERE (x->>'itemId')::bigint=item AND x->>'title'='منتج سابق');
 j:=catalog.save_shared_product(op,0,0,'منتج موحد','علامة','قطعة','{}','00000000000017');
 variant:=(j->>'variantId')::bigint;
 ASSERT variant>0;
 ASSERT catalog.operator_link_shared_identity(merchant,store,item,variant,1) IS NULL;
 ASSERT catalog.operator_link_shared_identity(op,store,item,variant,1)->>'itemId'=item::text;
 ASSERT catalog.operator_link_shared_identity(op,store,item,variant,1)->>'itemId'=item::text;
 ASSERT EXISTS(SELECT FROM catalog.owner_items WHERE id=item AND title='منتج موحد · قطعة' AND price_minor=100 AND stock_qty=5 AND revision=2);
 j:=catalog.save_shared_product(op,0,0,'منتج آخر','علامة','عبوة','{}','');
 second_variant:=(j->>'variantId')::bigint;
 j:=catalog.create_shared_catalogue_offer(merchant,store,second_variant,'89620000-0000-4000-8000-000000000004','قطعة',250,'YER',7,true);
 offer:=(j->>'itemId')::bigint;
 ASSERT offer>0;
 ASSERT catalog.update_item(merchant,store,offer,1,'منتج آخر · عبوة','قطعة',300,'YER',6,true)=2;
 ASSERT (catalog.create_shared_catalogue_offer(merchant,store,second_variant,'89620000-0000-4000-8000-000000000004','قطعة',250,'YER',7,true)->>'itemId')::bigint=offer;
 ASSERT catalog.create_shared_catalogue_offer(merchant,store,second_variant,'89620000-0000-4000-8000-000000000004','قطعة',251,'YER',7,true)='409'::jsonb;
 ASSERT catalog.create_shared_catalogue_offer(merchant,store,second_variant,'89620000-0000-4000-8000-000000000005','قطعة',250,'YER',7,true)='409'::jsonb;
 ASSERT catalog.update_item(merchant,store,item,2,'اسم غير مصرح','قطعة',100,'YER',5,true)=-1;
 ASSERT catalog.operator_variant_image(merchant,variant) IS NULL;
 ASSERT catalog.set_operator_variant_image(merchant,variant,'',data)=403;
 ASSERT catalog.set_operator_variant_image(op,variant,'',data)=200;
 digest:=encode(sha256(data),'hex');
 ASSERT catalog.operator_variant_image(op,variant)->>'digest'=digest;
 city:=geography.create_city(op,'YE','مدينة الصورة');
 area:=geography.create_service_area(op,city,'منطقة الصورة');
 ASSERT merchants.save_draft(merchant,store,1,'متجر اختبار','مدينة الصورة','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish_direct','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(catalog.public_item_images_for(store,ARRAY[item]::bigint[])) x
  WHERE x->>'digest'=digest);

 ASSERT catalog.set_operator_variant_image(op,variant,'',decode('ffd8ff01000000000000000000000000','hex'))=409;
 ASSERT catalog.set_operator_variant_image(op,variant,digest,''::bytea)=200;
 ASSERT catalog.operator_variant_image(op,variant)->>'digest'='';
 ASSERT catalog.public_item_images_for(store,ARRAY[item]::bigint[])='[]'::jsonb;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(catalog.operator_legacy_catalogue(op,0)) x WHERE (x->>'itemId')::bigint=item);
END;
$$;
ROLLBACK;
