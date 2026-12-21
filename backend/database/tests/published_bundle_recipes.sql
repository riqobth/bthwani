\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97101),(97102),(97103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97101000-0000-4000-8000-000000000001',97101),('97102000-0000-4000-8000-000000000002',97102),
 ('97103000-0000-4000-8000-000000000003',97103);
INSERT INTO operators.operators(id,person_id,state) VALUES (97101,97101,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97102,97102,'active'),(97103,97103,'active');
DO $$
DECLARE op uuid:='97101000-0000-4000-8000-000000000001'; m uuid:='97102000-0000-4000-8000-000000000002';
 other uuid:='97103000-0000-4000-8000-000000000003'; store bigint; item bigint; shared bigint; rev bigint;
 recipe uuid; key uuid:=gen_random_uuid(); result jsonb; receipt jsonb; v_stock uuid; ord bigint; order_key uuid:=gen_random_uuid();
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر النشر');
 PERFORM merchants.save_draft(m,store,1,'متجر النشر','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',100,'YER',10,true);
 SELECT stock_id,revision INTO v_stock,rev FROM catalog.store_items WHERE id=item;
 shared:=catalog.create_shared_offer(m,store,item,gen_random_uuid(),rev,120,'YER',true);
 result:=catalog.save_bundle_recipe(m,store,gen_random_uuid(),'حزمة',ARRAY[item,shared],ARRAY[2,3]);
 recipe:=(result->>'id')::uuid;
 ASSERT catalog.public_bundle_recipes(store,NULL)='[]'::jsonb;
 ASSERT catalog.bundle_publication(m,store,recipe)->>'revision'='0';
 ASSERT catalog.bundle_publication(other,store,recipe)='404'::jsonb;
 ASSERT catalog.set_bundle_publication(other,store,recipe,key,0,true)='404'::jsonb;
 receipt:=catalog.set_bundle_publication(m,store,recipe,key,0,true);
 ASSERT receipt->>'revision'='1' AND receipt->>'published'='true';
 ASSERT catalog.set_bundle_publication(m,store,recipe,key,0,true)=receipt;
 ASSERT catalog.set_bundle_publication(m,store,recipe,key,0,false)='409'::jsonb;
 ASSERT catalog.set_bundle_publication(m,store,recipe,gen_random_uuid(),0,false)='409'::jsonb;
 result:=catalog.public_bundle_recipes(store,NULL);
 ASSERT jsonb_array_length(result)=1 AND result->0->>'maxBundles'='2';
 ASSERT jsonb_array_length(result->0->'components')=2;
 ASSERT catalog.public_bundle_recipes(store,recipe)='[]'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=v_stock)=10;
 ASSERT NOT EXISTS(SELECT FROM inventory.reservations WHERE stock_id=v_stock);
 UPDATE catalog.store_items SET available=false WHERE id=shared;
 ASSERT catalog.public_bundle_recipes(store,NULL)='[]'::jsonb;
 UPDATE catalog.store_items SET available=true WHERE id=shared;
 ASSERT jsonb_array_length(catalog.public_bundle_recipes(store,NULL))=1;
 result:=catalog.set_bundle_publication(m,store,recipe,gen_random_uuid(),1,false);
 ASSERT result->>'revision'='2';
 ASSERT catalog.public_bundle_recipes(store,NULL)='[]'::jsonb;
 ASSERT catalog.set_bundle_publication(m,store,recipe,key,0,true)=receipt;
 ASSERT catalog.bundle_publication(m,store,recipe)->>'revision'='2';
 ord:=commerce.create_order(other,store,order_key,ARRAY[item,shared],ARRAY[2,3]);
 ASSERT ord>0;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=v_stock)=5;
 ASSERT (SELECT count(*) FROM inventory.reservations WHERE order_id=ord AND stock_id=v_stock AND state='held' AND quantity=5)=1;
 ASSERT commerce.create_order(other,store,order_key,ARRAY[item,shared],ARRAY[2,3])=ord;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=v_stock)=5;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE store_id=store;
 ASSERT catalog.set_bundle_publication(m,store,recipe,gen_random_uuid(),2,true)='404'::jsonb;
 ASSERT NOT has_table_privilege('scope_runtime','catalog.bundle_publications','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege('scope_runtime','catalog.public_bundle_recipe(uuid,bigint)','EXECUTE');
END;
$$;
ROLLBACK;
