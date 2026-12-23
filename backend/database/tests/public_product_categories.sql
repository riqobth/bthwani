\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92581),(92582);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92581000-0000-4000-8000-000000000001',92581),('92582000-0000-4000-8000-000000000001',92582);
INSERT INTO operators.operators(id,person_id,state) VALUES (92581,92581,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92582,92582,'active');
DO $$
DECLARE op uuid:='92581000-0000-4000-8000-000000000001';
 m uuid:='92582000-0000-4000-8000-000000000001';
 s bigint; draft bigint; city bigint; area bigint; v bigint; p bigint; c bigint; item bigint; private_item bigint;
 payload jsonb:='{"nameAr":"ألبان","nameEn":"Dairy","aliases":["حليب"],"active":true}';
 rows jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة التصنيفات');
 area:=geography.create_service_area(op,city,'منطقة التصنيفات');
 s:=merchants.create_draft(m,gen_random_uuid(),'متجر التصنيفات');
 ASSERT merchants.save_draft(m,s,1,'متجر التصنيفات','مدينة التصنيفات','شارع الاختبار','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,s,2,'publish_direct','')=3;
 ASSERT merchants.set_store_availability(m,s,1,true,'',true,true,next_service_area_ids=>ARRAY[area]::bigint[])=2;
 draft:=merchants.create_draft(m,gen_random_uuid(),'متجر غير منشور');
 v:=(catalog.save_shared_product(op,0,0,'حليب التصنيف','','قطعة','{}','00000000000017')->>'variantId')::bigint;
 SELECT product_id INTO p FROM catalog.shared_variants WHERE id=v;
 item:=(catalog.create_shared_catalogue_offer(m,s,v,gen_random_uuid(),'قطعة',100,'YER',5,true)->>'itemId')::bigint;
 PERFORM catalog.create_shared_catalogue_offer(m,draft,v,gen_random_uuid(),'قطعة',100,'YER',5,true);
 private_item:=catalog.create_item(m,s,gen_random_uuid(),'منتج خاص','قطعة',100,'YER',5,true);
 c:=(catalog.manage_product_category(op,'create',0,gen_random_uuid(),NULL,payload)->>'id')::bigint;
 ASSERT catalog.assign_product_category(op,p,1,c)->>'revision'='2';
 rows:=catalog.public_catalogue_with_pickup(s);
 ASSERT jsonb_array_length(rows)=2;
 ASSERT (SELECT x->'category'->>'id' FROM jsonb_array_elements(rows) x WHERE (x->>'id')::bigint=item)=c::text;
 ASSERT NOT (SELECT x ? 'category' FROM jsonb_array_elements(rows) x WHERE (x->>'id')::bigint=private_item);
 ASSERT catalog.public_catalogue_page(s,0)=rows;
 ASSERT catalog.public_gtin_catalogue(s,'00000000000017',true)->0->'category'->>'nameAr'='ألبان';
 ASSERT catalog.public_gtin_catalogue(s,'00000000000017',false)->0->'category'->'aliases'->>0='حليب';
 ASSERT (SELECT x->'category'->>'id' FROM jsonb_array_elements(catalog.public_central_catalogue(s)) x WHERE (x->>'id')::bigint=item)=c::text;
 ASSERT catalog.public_catalogue_with_pickup(draft)='[]'::jsonb;
 ASSERT catalog.public_central_catalogue(draft)='[]'::jsonb;
 ASSERT catalog.public_gtin_catalogue(draft,'00000000000017',true)='[]'::jsonb;
 ASSERT NOT has_function_privilege('scope_runtime','catalog.public_offer_category(bigint)','EXECUTE');
 ASSERT catalog.manage_product_category(op,'update',c,NULL,1,jsonb_set(payload,'{active}','false'))->>'revision'='2';
 ASSERT NOT (SELECT x ? 'category' FROM jsonb_array_elements(catalog.public_catalogue_page(s,0)) x WHERE (x->>'id')::bigint=item);
 ASSERT NOT (catalog.public_gtin_catalogue(s,'00000000000017',true)->0 ? 'category');
END;
$$;
ROLLBACK;
