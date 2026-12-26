\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92701),(92702);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92701000-0000-4000-8000-000000000001',92701),('92702000-0000-4000-8000-000000000001',92702);
INSERT INTO operators.operators(id,person_id,state) VALUES (92701,92701,'active');
DO $$
DECLARE op uuid:='92701000-0000-4000-8000-000000000001';
 other uuid:='92702000-0000-4000-8000-000000000001';
 png bytea:=decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNg+M/QAAADggGA8sg/+gAAAABJRU5ErkJggg==','base64');
 result jsonb; d text; icon text; product_id bigint; discovery_id bigint; order_value jsonb;
 product jsonb:='{"nameAr":"أيقونة منتجات الاختبار","nameEn":"","aliases":[],"active":true,"parentId":null,"sortOrder":5,"icon":"grid"}';
 discovery jsonb:='{"nameAr":"أيقونة الصفحة الرئيسية","destination":"stores","active":true,"sortOrder":5,"icon":"grid"}';
BEGIN
 ASSERT content.save_category_icon(other,png,'اختبار','مرجع') IS NULL;
 ASSERT content.list_category_icons(other) IS NULL;
 ASSERT content.save_category_icon(op,decode('000102','hex'),'اختبار','مرجع')='400';
 result:=content.save_category_icon(op,png,'اختبار','مرجع');
 d:=result->>'digest'; icon:='image:'||d;
 ASSERT d=encode(sha256(png),'hex');
 ASSERT content.save_category_icon(op,png,'اختبار','مرجع')=result;
 ASSERT content.save_category_icon(op,png,'اختبار آخر','مرجع')='409';
 ASSERT content.operator_category_icon(other,d) IS NULL;
 ASSERT content.operator_category_icon(op,d)=png;
 ASSERT content.public_category_icon(d) IS NULL;
 ASSERT NOT has_table_privilege('scope_runtime','content.category_icons','INSERT');
 ASSERT NOT has_table_privilege('scope_runtime','content.category_icons','UPDATE');
 ASSERT NOT has_function_privilege('scope_runtime','content.lock_category_icon_operator(uuid)','EXECUTE');
 ASSERT catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,
  product||jsonb_build_object('icon','image:'||repeat('0',64)))='400';
 ASSERT merchants.manage_discovery_category(op,0,gen_random_uuid(),NULL,
  discovery||jsonb_build_object('icon','image:'||repeat('0',64)))='400';
 product:=product||jsonb_build_object('icon',icon);
 discovery:=discovery||jsonb_build_object('icon',icon);
 result:=catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,product);
 product_id:=(result->>'id')::bigint;
 ASSERT product_id>0 AND result->>'icon'=icon;
 ASSERT content.public_category_icon(d)=png;
 result:=merchants.manage_discovery_category(op,0,gen_random_uuid(),NULL,discovery);
 discovery_id:=(result->>'id')::bigint;
 ASSERT discovery_id>0 AND result->>'icon'=icon;
 ASSERT catalog.manage_product_category(op,'update',product_id,NULL,99,product)='409';
 ASSERT catalog.manage_product_category(op,'update',product_id,NULL,1,
  product||'{"active":false}')->>'revision'='2';
 ASSERT content.public_category_icon(d)=png;
 SELECT jsonb_agg(jsonb_build_object('id',id,'revision',revision::text) ORDER BY sort_order DESC,id DESC)
 INTO order_value FROM merchants.discovery_categories;
 ASSERT jsonb_typeof(merchants.order_discovery_categories(op,order_value))='array';
 ASSERT (SELECT c.icon FROM merchants.discovery_categories c WHERE id=discovery_id)=icon;
 ASSERT merchants.manage_discovery_category(op,discovery_id,NULL,
  (SELECT revision FROM merchants.discovery_categories WHERE id=discovery_id),
  discovery||'{"active":false}')->>'active'='false';
 ASSERT content.public_category_icon(d) IS NULL;
 ASSERT content.operator_category_icon(op,d)=png;
END;
$$;
ROLLBACK;
