\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97201),(97202),(97203);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97201000-0000-4000-8000-000000000001',97201),('97202000-0000-4000-8000-000000000002',97202),
 ('97203000-0000-4000-8000-000000000003',97203);
INSERT INTO operators.operators(id,person_id,state) VALUES (97201,97201,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97202,97202,'active'),(97203,97203,'active');
DO $$
DECLARE op uuid:='97201000-0000-4000-8000-000000000001'; m uuid:='97202000-0000-4000-8000-000000000002';
 other uuid:='97203000-0000-4000-8000-000000000003'; store bigint; item bigint; shared bigint; output bigint;
 source_stock uuid; output_stock uuid; rev bigint; recipe uuid; po uuid; held_item bigint; held_stock uuid; held_recipe uuid; ord bigint; request uuid:=gen_random_uuid(); receipt jsonb;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر التجميع');
 PERFORM merchants.save_draft(m,store,1,'متجر التجميع','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',100,'YER',10,true);
 SELECT stock_id,revision INTO source_stock,rev FROM catalog.store_items WHERE id=item;
 shared:=catalog.create_shared_offer(m,store,item,gen_random_uuid(),rev,120,'YER',true);
 output:=catalog.create_item(m,store,gen_random_uuid(),'حزمة جاهزة','حزمة',500,'YER',0,true);
 SELECT stock_id INTO output_stock FROM catalog.store_items WHERE id=output;
 recipe:=(catalog.save_bundle_recipe(m,store,gen_random_uuid(),'حزمة',ARRAY[item,shared],ARRAY[2,3])->>'id')::uuid;
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',4)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),source_stock,NULL,4,'a','A',current_date+10);
 ASSERT inventory.assemble_bundle(other,store,request,recipe,output,2)='404'::jsonb;
 ASSERT inventory.assemble_bundle(m,store,request,recipe,item,1)='409'::jsonb;
 ASSERT inventory.assemble_bundle(m,store,request,recipe,output,3)='409'::jsonb;
 receipt:=inventory.assemble_bundle(m,store,request,recipe,output,2);
 ASSERT receipt->>'bundles'='2' AND jsonb_array_length(receipt->'movements')=2;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=source_stock)=4;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=output_stock)=2;
 ASSERT (SELECT sum(quantity) FROM inventory.stock_lot_balances WHERE stock_id=source_stock)=4;
 ASSERT (SELECT count(*) FROM inventory.movements WHERE assembly_id=request)=2;
 ASSERT inventory.assemble_bundle(m,store,request,recipe,output,2)=receipt;
 ASSERT inventory.assemble_bundle(m,store,request,recipe,output,1)='409'::jsonb;
 ASSERT inventory.assemble_bundle(m,store,gen_random_uuid(),recipe,output,1)='409'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=source_stock)=4;
 held_item:=catalog.create_item(m,store,gen_random_uuid(),'مكوّن محجوز','قطعة',100,'YER',10,true);
 SELECT stock_id INTO held_stock FROM catalog.store_items WHERE id=held_item;
 held_recipe:=(catalog.save_bundle_recipe(m,store,gen_random_uuid(),'حزمة محجوزة',ARRAY[held_item],ARRAY[2])->>'id')::uuid;
 ord:=commerce.create_order(other,store,gen_random_uuid(),ARRAY[held_item],ARRAY[6]);
 ASSERT ord>0;
 ASSERT inventory.assemble_bundle(m,store,gen_random_uuid(),held_recipe,output,3)='409'::jsonb;
 ASSERT inventory.assemble_bundle(m,store,gen_random_uuid(),held_recipe,output,2)->>'bundles'='2';
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=held_stock)=0;
 ASSERT (SELECT quantity FROM inventory.reservations WHERE order_id=ord AND stock_id=held_stock AND state='held')=6;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE store_id=store;
 ASSERT inventory.assemble_bundle(m,store,request,recipe,output,2)='404'::jsonb;
 ASSERT NOT has_table_privilege('scope_runtime','inventory.bundle_assemblies','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
