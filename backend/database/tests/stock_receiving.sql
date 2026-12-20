\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (95001),(95002),(95003),(95004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('95001000-0000-4000-8000-000000000001',95001),
 ('95002000-0000-4000-8000-000000000001',95002),
 ('95003000-0000-4000-8000-000000000001',95003),
 ('95004000-0000-4000-8000-000000000001',95004);
INSERT INTO operators.operators(id,person_id,state) VALUES (95001,95001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (95002,95002,'active'),(95004,95004,'active');
DO $$
DECLARE
 op uuid:='95001000-0000-4000-8000-000000000001';
 merchant uuid:='95002000-0000-4000-8000-000000000001';
 customer uuid:='95003000-0000-4000-8000-000000000001';
 other uuid:='95004000-0000-4000-8000-000000000001';
 store bigint; item bigint; ord bigint; target_stock uuid; movement bigint; latest bigint;
 request uuid:='95002000-0000-4000-8000-000000000010'; receipt jsonb;
BEGIN
 store:=merchants.create_draft(merchant,'95002000-0000-4000-8000-000000000002','متجر الجرد');
 PERFORM merchants.save_draft(merchant,store,1,'متجر الجرد','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(merchant,store,'95002000-0000-4000-8000-000000000003','صنف مجاني','قطعة',0,'YER',10,true);
 ord:=commerce.create_order_with_tender(customer,store,'95003000-0000-4000-8000-000000000004',
  ARRAY[item],ARRAY[3],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT ord>0;
 SELECT stock_id INTO target_stock FROM catalog.store_items WHERE id=item;
 SELECT max(id) INTO movement FROM inventory.movements WHERE stock_id=target_stock;

 ASSERT inventory.receive_stock(other,store,item,request,target_stock,4,'delivery-1')='404'::jsonb;
 ASSERT inventory.receive_stock(merchant,store,item,request,target_stock,0,'delivery-1')='400'::jsonb;
 receipt:=inventory.receive_stock(merchant,store,item,request,target_stock,4,'delivery-1');
 ASSERT receipt->>'availableBefore'='7' AND receipt->>'availableAfter'='11' AND receipt->>'quantity'='4';
 ASSERT inventory.receive_stock(merchant,store,item,request,target_stock,4,'delivery-1')=receipt;
 ASSERT inventory.receive_stock(merchant,store,item,request,target_stock,5,'delivery-1')='409'::jsonb;
 ASSERT inventory.receive_stock(merchant,store,item,gen_random_uuid(),target_stock,4,'delivery-1')='409'::jsonb;
 ASSERT (inventory.receive_stock(merchant,store,item,gen_random_uuid(),target_stock,2,'delivery-2')->>'availableAfter')='13';
 ASSERT (SELECT sum(quantity) FROM inventory.reservations WHERE stock_id=target_stock AND state='held')=3;
 ASSERT (SELECT count(*) FROM inventory.movements WHERE stock_id=target_stock AND kind='receive')=2;
 ASSERT inventory.owner_stock_detail(merchant,store,item)->'recentMovements'->0->>'kind'='receive';
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','inventory.stock_receipts','SELECT,INSERT,UPDATE,DELETE');
 ASSERT has_function_privilege('scope_runtime','inventory.receive_stock(uuid,bigint,bigint,uuid,uuid,integer,text)','EXECUTE');
END $$;
ROLLBACK;
