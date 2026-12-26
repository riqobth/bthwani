\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92801),(92802);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92801000-0000-4000-8000-000000000001',92801),('92802000-0000-4000-8000-000000000001',92802);
INSERT INTO operators.operators(id,person_id,state) VALUES (92801,92801,'active');
DO $$
DECLARE op uuid:='92801000-0000-4000-8000-000000000001'; other uuid:='92802000-0000-4000-8000-000000000001';
 key uuid:=gen_random_uuid(); category bigint; retired bigint; unclassified bigint; result jsonb; before_count bigint; category_result jsonb;
BEGIN
 SELECT id INTO category FROM catalog.product_categories WHERE active ORDER BY id LIMIT 1;
 ASSERT category>0;
 SELECT count(*) INTO before_count FROM catalog.shared_products;
 ASSERT catalog.create_categorized_shared_product(other,key,category,'منتج اختبار','','عبوة','{}','') IS NULL;
 ASSERT catalog.create_categorized_shared_product(op,key,NULL,'منتج اختبار','','عبوة','{}','')='400';
 ASSERT catalog.create_categorized_shared_product(op,key,9223372036854775807,'منتج اختبار','','عبوة','{}','')='409';
 ASSERT (SELECT count(*) FROM catalog.shared_products)=before_count;
 result:=catalog.create_categorized_shared_product(op,key,category,'منتج اختبار','','عبوة','{}','');
 ASSERT (result->>'categoryId')::bigint=category AND (result->>'revision')::bigint=2;
 ASSERT catalog.create_categorized_shared_product(op,key,category,'منتج اختبار','','عبوة','{}','')=result;
 ASSERT catalog.create_categorized_shared_product(op,key,category,'منتج آخر','','عبوة','{}','')='409';
 ASSERT (SELECT count(*) FROM catalog.shared_products)=before_count+1;
 ASSERT catalog.add_shared_product_variant(op,0,0,'منتج آخر','','عبوة','{}','')='400';
 ASSERT catalog.add_shared_product_variant(op,(result->>'productId')::bigint,1,'منتج اختبار','','عبوة ثانية','{}','')='409';
 category_result:=catalog.add_shared_product_variant(op,(result->>'productId')::bigint,2,'منتج اختبار','','عبوة ثانية','{}','');
 ASSERT (category_result->>'categoryId')::bigint=category AND (category_result->>'revision')::bigint=3;
 INSERT INTO catalog.shared_products(title,brand) VALUES ('منتج بلا تصنيف للاختبار','') RETURNING id INTO unclassified;
 ASSERT catalog.add_shared_product_variant(op,unclassified,1,'منتج بلا تصنيف للاختبار','','عبوة','{}','')='409';
 DELETE FROM catalog.shared_products WHERE id=unclassified;
 ASSERT NOT has_function_privilege('scope_runtime','catalog.save_shared_product(uuid,bigint,bigint,text,text,text,jsonb,text)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','catalog.shared_product_creations','INSERT');
 category_result:=catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,
  '{"nameAr":"تصنيف متوقف للاختبار","nameEn":"","aliases":[],"active":true,"parentId":null,"sortOrder":1,"icon":"grid"}');
 retired:=(category_result->>'id')::bigint;
 ASSERT catalog.manage_product_category(op,'update',retired,NULL,1,
  '{"nameAr":"تصنيف متوقف للاختبار","nameEn":"","aliases":[],"active":false,"parentId":null,"sortOrder":1,"icon":"grid"}')->>'active'='false';
 ASSERT catalog.create_categorized_shared_product(op,gen_random_uuid(),retired,'منتج مرفوض','','عبوة','{}','')='409';
 ASSERT (SELECT count(*) FROM catalog.shared_products)=before_count+1;
END;
$$;
ROLLBACK;
