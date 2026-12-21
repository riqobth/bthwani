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
 fresh_branch uuid:='95002000-0000-4000-8000-000000000021';
 branch uuid:='95002000-0000-4000-8000-000000000020'; located uuid;
 request uuid:='95002000-0000-4000-8000-000000000010'; receipt jsonb;
BEGIN
 store:=merchants.create_draft(merchant,'95002000-0000-4000-8000-000000000002','متجر الجرد');
 PERFORM merchants.save_draft(merchant,store,1,'متجر الجرد','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(merchant,store,'95002000-0000-4000-8000-000000000003','صنف مجاني','قطعة',0,'YER',10,true);

 INSERT INTO geography.cities(id,country_code,name,created_by) VALUES(95001,'YE','مدينة الجرد',95001);
 INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES(95001,95001,'منطقة الجرد',95001);
 PERFORM merchants.save_store_branch(merchant,store,branch,0,'فرع الجرد','شارع الفرع',95001,true);
 SELECT stock_id INTO target_stock FROM catalog.store_items WHERE id=item;
 receipt:=inventory.transfer_branch_stock(merchant,store,item,gen_random_uuid(),branch,'to_branch',6,1);
 ASSERT receipt->>'branchAvailableAfter'='6';
 SELECT id INTO located FROM inventory.stock WHERE parent_stock_id=target_stock AND branch_id=branch;
 ord:=commerce.create_order_on_stock(customer,store,'95003000-0000-4000-8000-000000000004',
  ARRAY[item],ARRAY[2],'pickup',NULL,NULL,NULL,branch);
 ASSERT ord>0;
 SELECT max(id) INTO movement FROM inventory.movements WHERE stock_id=located;
 ASSERT inventory.owner_stock_locations(merchant,store,item)->'branches'->0->'countBasis'->>'stockId'=located::text;
 ASSERT inventory.count_branch_stock(other,store,item,request,located,branch,movement,5)='404'::jsonb;
 ASSERT inventory.count_branch_stock(merchant,store,item,request,located,gen_random_uuid(),movement,5)='404'::jsonb;
 ASSERT inventory.count_branch_stock(merchant,store,item,request,located,branch,movement,1)='409'::jsonb;
 receipt:=inventory.count_branch_stock(merchant,store,item,request,located,branch,movement,5);
 ASSERT receipt->>'heldQty'='2' AND receipt->>'availableBefore'='4' AND receipt->>'availableAfter'='3'
  AND receipt->>'branchId'=branch::text;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=target_stock)=4;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=located)=3;
 ASSERT inventory.count_branch_stock(merchant,store,item,request,located,branch,movement,5)=receipt;
 ASSERT inventory.count_branch_stock(merchant,store,item,request,located,branch,movement,6)='409'::jsonb;
 ASSERT inventory.count_branch_stock(merchant,store,item,gen_random_uuid(),located,branch,movement,5)='409'::jsonb;

 PERFORM merchants.save_store_branch(merchant,store,fresh_branch,0,'فرع استلام','شارع آخر',95001,true);
 receipt:=inventory.receive_branch_stock(merchant,store,item,gen_random_uuid(),target_stock,fresh_branch,4,'delivery-branch');
 ASSERT receipt->>'availableBefore'='0' AND receipt->>'availableAfter'='4';
 ASSERT receipt->>'stockId'=target_stock::text AND receipt->>'branchId'=fresh_branch::text;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=(receipt->>'locationStockId')::uuid)=4;
 ASSERT inventory.receive_branch_stock(other,store,item,gen_random_uuid(),target_stock,fresh_branch,1,'other')='404'::jsonb;
 ASSERT inventory.receive_branch_stock(merchant,store,item,gen_random_uuid(),target_stock,fresh_branch,4,'delivery-branch')='409'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=target_stock)=4;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=located)=3;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','inventory.receive_branch_stock(uuid,bigint,bigint,uuid,uuid,uuid,integer,text)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.branch_counts','SELECT,INSERT,UPDATE,DELETE');
 ASSERT has_function_privilege('scope_runtime','inventory.count_branch_stock(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer)','EXECUTE');
END $$;
ROLLBACK;
