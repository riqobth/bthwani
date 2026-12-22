\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97001),(97002),(97003),(97004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97001000-0000-4000-8000-000000000001',97001),('97002000-0000-4000-8000-000000000002',97002),
 ('97003000-0000-4000-8000-000000000003',97003),('97004000-0000-4000-8000-000000000004',97004);
INSERT INTO operators.operators(id,person_id,state) VALUES (97001,97001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97002,97002,'active'),(97003,97003,'active');
DO $$
DECLARE op uuid:='97001000-0000-4000-8000-000000000001'; m uuid:='97002000-0000-4000-8000-000000000002';
 other uuid:='97003000-0000-4000-8000-000000000003'; customer uuid:='97004000-0000-4000-8000-000000000004';
 store bigint; item bigint; shared bigint; output bigint; source_stock uuid; output_stock uuid; recipe uuid; po uuid;
 request uuid:=gen_random_uuid(); receipt jsonb; lot uuid; ord bigint; legacy uuid:=gen_random_uuid();
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الدفعات');
 PERFORM merchants.save_draft(m,store,1,'متجر الدفعات','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',100,'YER',0,true);
 SELECT stock_id INTO source_stock FROM catalog.store_items WHERE id=item;
 shared:=catalog.create_shared_offer(m,store,item,gen_random_uuid(),1,120,'YER',true);
 output:=catalog.create_item(m,store,gen_random_uuid(),'حزمة','حزمة',500,'YER',0,true);
 SELECT stock_id INTO output_stock FROM catalog.store_items WHERE id=output;
 recipe:=(catalog.save_bundle_recipe(m,store,gen_random_uuid(),'حزمة',ARRAY[item,shared],ARRAY[1,1])->>'id')::uuid;
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',6)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),source_stock,NULL,2,'a','A',current_date+10);
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),source_stock,NULL,4,'b','B',current_date+20);
 ASSERT inventory.assemble_bundle_with_lot(other,store,request,recipe,output,2,'OUT')='404'::jsonb;
 ASSERT inventory.assemble_bundle_with_lot(m,store,request,recipe,output,4,'OUT')='409'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=source_stock)=6;
 receipt:=inventory.assemble_bundle_with_lot(m,store,request,recipe,output,2,'OUT');
 ASSERT receipt->>'bundles'='2' AND jsonb_array_length(receipt->'lotTrace'->'inputs')=2;
 ASSERT receipt->'lotTrace'->'output'->>'expiresOn'=to_char(current_date+10,'YYYY-MM-DD');
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=source_stock)=2;
 -- An untracked remainder cannot silently supply a tracked assembly.
 UPDATE inventory.stock SET available_qty=4 WHERE id=source_stock;
 ASSERT inventory.assemble_bundle_with_lot(m,store,gen_random_uuid(),recipe,output,2,'MIXED')='409'::jsonb;
 ASSERT (SELECT sum(quantity) FROM inventory.stock_lot_balances WHERE stock_id=source_stock)=2;
 UPDATE inventory.stock SET available_qty=2 WHERE id=source_stock;
 UPDATE inventory.stock_lots SET expires_on=NULL WHERE root_stock_id=source_stock AND code='B';
 ASSERT inventory.assemble_bundle_with_lot(m,store,gen_random_uuid(),recipe,output,1,'UNDATED')='409'::jsonb;
 ASSERT (SELECT sum(quantity) FROM inventory.stock_lot_balances WHERE stock_id=source_stock)=2;
 UPDATE inventory.stock_lots SET expires_on=current_date+20 WHERE root_stock_id=source_stock AND code='B';
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=output_stock)=2;
 ASSERT inventory.assemble_bundle_with_lot(m,store,request,recipe,output,2,'OUT')=receipt;
 ASSERT inventory.assemble_bundle_with_lot(m,store,request,recipe,output,2,'OTHER')='409'::jsonb;
 ASSERT inventory.assemble_bundle(m,store,request,recipe,output,2)='409'::jsonb;
 ASSERT inventory.assemble_bundle_with_lot(m,store,gen_random_uuid(),recipe,output,1,'OUT')='409'::jsonb;
 ASSERT inventory.assemble_bundle_with_lot(m,store,gen_random_uuid(),recipe,item,1,'OUT2')='409'::jsonb;
 lot:=(receipt->'lotTrace'->'output'->>'lotId')::uuid;
 ord:=commerce.create_order(customer,store,gen_random_uuid(),ARRAY[output],ARRAY[1]);
 ASSERT ord>0;
 ASSERT (SELECT lots->0->>'lotId' FROM inventory.reservation_lot_allocations WHERE order_id=ord AND stock_id=output_stock)=lot::text;
 PERFORM inventory.finish_reservation(ord,output_stock,'released');
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=output_stock AND lot_id=lot)=2;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE root_stock_id=source_stock;
 ASSERT inventory.assemble_bundle_with_lot(m,store,gen_random_uuid(),recipe,output,1,'OUT3')='409'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=source_stock)=2;
 -- Legacy untracked requests retain their original shape and cannot switch modes.
 item:=catalog.create_item(m,store,gen_random_uuid(),'مكوّن','قطعة',100,'YER',3,true);
 recipe:=(catalog.save_bundle_recipe(m,store,gen_random_uuid(),'أخرى',ARRAY[item],ARRAY[1])->>'id')::uuid;
 receipt:=inventory.assemble_bundle(m,store,legacy,recipe,output,1);
 ASSERT NOT (receipt ? 'lotTrace') AND inventory.assemble_bundle(m,store,legacy,recipe,output,1)=receipt;
 ASSERT inventory.assemble_bundle_with_lot(m,store,legacy,recipe,output,1,'OUT4')='409'::jsonb;
 ASSERT NOT has_table_privilege('scope_runtime','inventory.bundle_assemblies','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
