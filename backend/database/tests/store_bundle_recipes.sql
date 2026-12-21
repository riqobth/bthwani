\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97001),(97002),(97003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97001000-0000-4000-8000-000000000001',97001),('97002000-0000-4000-8000-000000000002',97002),
 ('97003000-0000-4000-8000-000000000003',97003);
INSERT INTO operators.operators(id,person_id,state) VALUES (97001,97001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97002,97002,'active'),(97003,97003,'active');
DO $$
DECLARE op uuid:='97001000-0000-4000-8000-000000000001'; m uuid:='97002000-0000-4000-8000-000000000002';
 other uuid:='97003000-0000-4000-8000-000000000003'; store bigint; foreign_store bigint;
 item bigint; shared bigint; foreign_item bigint; rev bigint; v_stock uuid; qty integer;
 key uuid:=gen_random_uuid(); saved jsonb; n integer;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر وصفة');
 PERFORM merchants.save_draft(m,store,1,'متجر وصفة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 foreign_store:=merchants.create_draft(other,gen_random_uuid(),'متجر آخر');
 PERFORM merchants.save_draft(other,foreign_store,1,'متجر آخر','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,foreign_store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',100,'YER',10,true);
 foreign_item:=catalog.create_item(other,foreign_store,gen_random_uuid(),'خبز','قطعة',100,'YER',5,true);
 SELECT stock_id,revision INTO v_stock,rev FROM catalog.store_items WHERE id=item;
 shared:=catalog.create_shared_offer(m,store,item,gen_random_uuid(),rev,120,'YER',true);
 SELECT available_qty INTO qty FROM inventory.stock WHERE id=v_stock;
 saved:=catalog.save_bundle_recipe(m,store,key,'حزمة',ARRAY[shared,item],ARRAY[3,2]);
 ASSERT saved->>'requestId'=key::text AND jsonb_array_length(saved->'components')=2;
 ASSERT catalog.save_bundle_recipe(m,store,key,'حزمة',ARRAY[item,shared],ARRAY[2,3])=saved;
 ASSERT catalog.save_bundle_recipe(m,store,key,'حزمة',ARRAY[item,shared],ARRAY[2,4])='409'::jsonb;
 ASSERT catalog.save_bundle_recipe(m,store,key,'اسم مختلف',ARRAY[item,shared],ARRAY[2,3])='409'::jsonb;
 ASSERT catalog.save_bundle_recipe(other,store,gen_random_uuid(),'حزمة',ARRAY[item],ARRAY[1])='404'::jsonb;
 ASSERT catalog.save_bundle_recipe(m,store,gen_random_uuid(),'حزمة',ARRAY[foreign_item],ARRAY[1])='409'::jsonb;
 ASSERT catalog.save_bundle_recipe(m,store,gen_random_uuid(),'حزمة',ARRAY[item,item],ARRAY[1,1])='400'::jsonb;
 ASSERT catalog.save_bundle_recipe(m,store,gen_random_uuid(),'حزمة',ARRAY[item],ARRAY[0])='400'::jsonb;
 ASSERT catalog.list_bundle_recipes(m,store,NULL)=jsonb_build_array(saved);
 ASSERT catalog.list_bundle_recipes(other,store,NULL)='404'::jsonb;
 ASSERT catalog.list_bundle_recipes(m,store,(saved->>'id')::uuid)='[]'::jsonb;
 UPDATE catalog.store_items SET available=false WHERE id=shared;
 ASSERT catalog.save_bundle_recipe(m,store,key,'حزمة',ARRAY[item,shared],ARRAY[2,3])=saved;
 ASSERT catalog.save_bundle_recipe(m,store,gen_random_uuid(),'حزمة',ARRAY[shared],ARRAY[1])='409'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=v_stock)=qty;
 SELECT count(*) INTO n FROM inventory.reservations WHERE stock_id=v_stock;
 ASSERT n=0;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE store_id=store;
 ASSERT catalog.list_bundle_recipes(m,store,NULL)='404'::jsonb;
 ASSERT catalog.save_bundle_recipe(m,store,key,'حزمة',ARRAY[item,shared],ARRAY[2,3])='404'::jsonb;
 ASSERT NOT has_table_privilege('scope_runtime','catalog.bundle_recipes','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','catalog.bundle_recipe_components','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
