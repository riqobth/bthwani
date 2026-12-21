\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96901),(96902),(96903);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96901000-0000-4000-8000-000000000001',96901),('96902000-0000-4000-8000-000000000002',96902),
 ('96903000-0000-4000-8000-000000000003',96903);
INSERT INTO operators.operators(id,person_id,state) VALUES (96901,96901,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96902,96902,'active'),(96903,96903,'active');
DO $$
DECLARE op uuid:='96901000-0000-4000-8000-000000000001'; m uuid:='96902000-0000-4000-8000-000000000002';
 other uuid:='96903000-0000-4000-8000-000000000003'; store bigint; item bigint; shared bigint; separate bigint; v_stock uuid;
 rev bigint; po uuid; before_qty integer;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الحزم');
 PERFORM merchants.save_draft(m,store,1,'متجر الحزم','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',100,'YER',10,true);
 SELECT stock_id,revision INTO v_stock,rev FROM catalog.store_items WHERE id=item;
 shared:=catalog.create_shared_offer(m,store,item,gen_random_uuid(),rev,120,'YER',true);
 separate:=catalog.create_item(m,store,gen_random_uuid(),'خبز','قطعة',100,'YER',9,true);
 SELECT available_qty INTO before_qty FROM inventory.stock WHERE id=v_stock;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item,shared],ARRAY[2,3])='{"maxBundles":2}'::jsonb;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item,shared,separate],ARRAY[2,3,5])='{"maxBundles":1}'::jsonb;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item],ARRAY[11])='{"maxBundles":0}'::jsonb;
 ASSERT inventory.owner_bundle_availability(other,store,ARRAY[item],ARRAY[1])='404'::jsonb;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item,item],ARRAY[1,1])='400'::jsonb;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item],ARRAY[0])='400'::jsonb;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item,9223372036854775807],ARRAY[1,1])='400'::jsonb;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item,969999999],ARRAY[1,1])='409'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=v_stock)=before_qty;
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',4)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),v_stock,NULL,4,'a','A',current_date+10);
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item,shared],ARRAY[2,3])='{"maxBundles":2}'::jsonb;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE root_stock_id=v_stock;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[item,shared],ARRAY[2,3])='{"maxBundles":2}'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=v_stock)=before_qty+4;
 ASSERT has_function_privilege('scope_runtime','inventory.owner_bundle_availability(uuid,bigint,bigint[],integer[])','EXECUTE');
END;
$$;
ROLLBACK;
