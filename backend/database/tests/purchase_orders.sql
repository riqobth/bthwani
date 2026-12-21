\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (95101),(95102),(95103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('95101000-0000-4000-8000-000000000001',95101),
 ('95102000-0000-4000-8000-000000000001',95102),
 ('95103000-0000-4000-8000-000000000001',95103);
INSERT INTO operators.operators(id,person_id,state) VALUES (95101,95101,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (95102,95102,'active'),(95103,95103,'active');
DO $$
DECLARE
 op uuid:='95101000-0000-4000-8000-000000000001';
 merchant uuid:='95102000-0000-4000-8000-000000000001';
 other uuid:='95103000-0000-4000-8000-000000000001';
 create_key uuid:=gen_random_uuid(); receipt_key uuid:=gen_random_uuid();
 store bigint; item bigint; stock uuid; order_key uuid; order_data jsonb; receipt jsonb;
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر الشراء');
 PERFORM merchants.save_draft(merchant,store,1,'متجر الشراء','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف الشراء','قطعة',0,'YER',10,true);
 SELECT stock_id INTO stock FROM catalog.store_items WHERE id=item;
 ASSERT inventory.create_purchase_order(other,store,item,create_key,'مورد',8)='404'::jsonb;
 ASSERT inventory.create_purchase_order(merchant,store,item,create_key,'مورد',0)='400'::jsonb;
 order_data:=inventory.create_purchase_order(merchant,store,item,create_key,'مورد',8);
 order_key:=(order_data->>'id')::uuid;
 ASSERT order_key IS NOT NULL;
 ASSERT inventory.create_purchase_order(merchant,store,item,create_key,'مورد',8)=order_data;
 ASSERT inventory.create_purchase_order(merchant,store,item,create_key,'مورد',9)='409'::jsonb;
 ASSERT inventory.purchase_order_page(other,store,item,NULL)='404'::jsonb;
 ASSERT inventory.receive_purchase_order(other,store,item,order_key,receipt_key,stock,NULL,3,'delivery-1')='404'::jsonb;
 receipt:=inventory.receive_purchase_order(merchant,store,item,order_key,receipt_key,stock,NULL,3,'delivery-1');
 ASSERT receipt->>'availableAfter'='13';
 ASSERT inventory.receive_purchase_order(merchant,store,item,order_key,receipt_key,stock,NULL,3,'delivery-1')=receipt;
 ASSERT inventory.receive_purchase_order(merchant,store,item,order_key,receipt_key,stock,NULL,4,'delivery-1')='409'::jsonb;
 ASSERT inventory.receive_purchase_order(merchant,store,item,order_key,gen_random_uuid(),stock,NULL,6,'delivery-2')='409'::jsonb;
 ASSERT inventory.receive_purchase_order(merchant,store,item,order_key,gen_random_uuid(),stock,NULL,5,'delivery-2')->>'availableAfter'='18';
 ASSERT inventory.purchase_order_page(merchant,store,item,NULL)->0->>'received'='8';
 ASSERT inventory.receive_purchase_order(merchant,store,item,order_key,gen_random_uuid(),stock,NULL,1,'delivery-3')='409'::jsonb;
 ASSERT (SELECT count(*) FROM inventory.purchase_order_receipts l WHERE l.order_id=order_key)=2;
 ASSERT (SELECT count(*) FROM inventory.movements WHERE stock_id=stock AND kind='receive')=2;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_orders','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_order_receipts','SELECT,INSERT,UPDATE,DELETE');
 ASSERT has_function_privilege('scope_runtime','inventory.receive_purchase_order(uuid,bigint,bigint,uuid,uuid,uuid,uuid,integer,text)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','inventory.purchase_actor(uuid,bigint)','EXECUTE');
END $$;
ROLLBACK;
