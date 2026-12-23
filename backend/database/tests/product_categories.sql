\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92561),(92562),(92563);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92561000-0000-4000-8000-000000000001',92561),('92562000-0000-4000-8000-000000000001',92562),
 ('92563000-0000-4000-8000-000000000001',92563);
INSERT INTO operators.operators(id,person_id,state) VALUES (92561,92561,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92562,92562,'active'),(92563,92563,'active');
DO $$
DECLARE op uuid:='92561000-0000-4000-8000-000000000001'; m uuid:='92562000-0000-4000-8000-000000000001';
 other uuid:='92563000-0000-4000-8000-000000000001'; key uuid:=gen_random_uuid();
 payload jsonb:='{"nameAr":"ألبان","nameEn":"Dairy","aliases":["حليب"],"active":true}';
 c bigint; p bigint; v bigint; i bigint; s bigint; r bigint; ir bigint; private_product bigint; other_product bigint; result jsonb;
BEGIN
 s:=merchants.create_draft(m,gen_random_uuid(),'متجر تصنيف');
 v:=(catalog.save_shared_product(op,0,0,'حليب طازج','','قطعة','{}','')->>'variantId')::bigint;
 SELECT product_id INTO p FROM catalog.shared_variants WHERE id=v;
 i:=(catalog.create_shared_catalogue_offer(m,s,v,gen_random_uuid(),'قطعة',100,'YER',5,true)->>'itemId')::bigint;
 SELECT revision INTO r FROM catalog.shared_products WHERE id=p;
 SELECT revision INTO ir FROM catalog.store_items WHERE id=i;
 ASSERT catalog.manage_product_category(m,'create',0,key,NULL,payload) IS NULL;
 result:=catalog.manage_product_category(op,'create',0,key,NULL,payload);
 c:=(result->>'id')::bigint;
 ASSERT c>0 AND catalog.manage_product_category(op,'create',0,key,NULL,payload)=result;
 ASSERT catalog.manage_product_category(op,'create',0,key,NULL,jsonb_set(payload,'{nameAr}','"غيره"'))='409';
 ASSERT catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,payload)='409';
 ASSERT catalog.product_category_page(m,0) IS NULL;
 ASSERT catalog.suggest_product_categories(other,s,'["حليب طازج"]') IS NULL;
 ASSERT catalog.suggest_product_categories(m,s,'["حليب طازج","حليبي","DAIRY"]')->0->0->>'id'=c::text;
 ASSERT jsonb_array_length(catalog.suggest_product_categories(m,s,'["حليبي"]')->0)=0;
 ASSERT catalog.assign_product_category(m,p,r,c) IS NULL;
 result:=catalog.submit_proposal(m,s,gen_random_uuid(),'store','منتج خاص','','قطعة','{}','');
 result:=catalog.resolve_proposal(op,(result->>'id')::bigint,'create',0,'');
 private_product:=(result->'variant'->>'productId')::bigint;
 ASSERT private_product>0 AND catalog.assign_product_category(op,private_product,1,c)='404';
 ASSERT result->'variant'->>'categoryId' IS NULL;
 ASSERT catalog.assign_product_category(op,p,r,c)->>'revision'=(r+1)::text;
 ASSERT (SELECT revision FROM catalog.store_items WHERE id=i)=ir+1;
 ASSERT catalog.assign_product_category(op,p,r,c)='409';
 ASSERT catalog.shared_variant_json(v)->>'categoryId'=c::text;
 ASSERT catalog.manage_product_category(op,'update',c,NULL,1,jsonb_set(payload,'{active}','false'))->>'revision'='2';
 ASSERT catalog.assign_product_category(op,p,r+1,c)->>'revision'=(r+1)::text;

 ASSERT jsonb_array_length(catalog.suggest_product_categories(m,s,'["حليب طازج"]')->0)=0;
 other_product:=(catalog.save_shared_product(op,0,0,'منتج آخر للتصنيف','','قطعة','{}','')->>'productId')::bigint;
 ASSERT catalog.assign_product_category(op,other_product,1,c)='409';
 ASSERT catalog.assign_product_category(op,p,r+1,NULL)->>'revision'=(r+2)::text;
 ASSERT catalog.manage_product_category(op,'update',c,NULL,1,payload)='409';
 ASSERT (SELECT count(*) FROM catalog.product_category_events WHERE category_id=c)=2;
 ASSERT EXISTS(SELECT FROM catalog.product_category_events WHERE category_id=c AND actor=op
  AND previous->>'active'='true' AND current_value->>'active'='false');
END;
$$;
ROLLBACK;
