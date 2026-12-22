\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1987401),(1987402),(1987403);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19874010-0000-4000-8000-000000000001',1987401),
 ('19874020-0000-4000-8000-000000000001',1987402),
 ('19874030-0000-4000-8000-000000000001',1987403);
INSERT INTO operators.operators(id,person_id,state) VALUES (1987401,1987401,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (1987402,1987402,'active'),(1987403,1987403,'active');
DO $$
DECLARE op uuid:='19874010-0000-4000-8000-000000000001';
 m uuid:='19874020-0000-4000-8000-000000000001'; other uuid:='19874030-0000-4000-8000-000000000001';
 store bigint; item bigint; city bigint; area bigint; root uuid; branch uuid:=gen_random_uuid(); located uuid;
 rev bigint; movement bigint; req uuid:=gen_random_uuid(); result jsonb; legacy uuid:=gen_random_uuid();
BEGIN
 city:=geography.create_city(op,'YE','مدينة فروق الجرد');
 area:=geography.create_service_area(op,city,'منطقة فروق الجرد');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر فروق الجرد');
 PERFORM merchants.save_draft(m,store,1,'متجر فروق الجرد','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع الجرد','شارع',area,true);
 item:=catalog.create_item(m,store,gen_random_uuid(),'صنف الجرد','قطعة',100,'YER',10,true);
 SELECT stock_id,revision INTO root,rev FROM catalog.store_items WHERE id=item;
 SELECT max(id) INTO movement FROM inventory.movements WHERE stock_id=root;
 ASSERT inventory.approve_stock_count(other,store,item,req,root,NULL,NULL,false,movement,8,'عد فعلي')='404'::jsonb;
 ASSERT inventory.approve_stock_count(m,store,item,req,root,NULL,NULL,false,movement,8,NULL)='400'::jsonb;
 ASSERT inventory.approve_stock_count(m,store,item,req,root,NULL,NULL,false,movement,8,' ')='400'::jsonb;
 result:=inventory.approve_stock_count(m,store,item,req,root,NULL,NULL,false,movement,8,'عد فعلي');
 ASSERT result->>'differenceQty'='-2' AND result->>'reason'='عد فعلي' AND result->>'approvedBy'='1987402';
 ASSERT inventory.approve_stock_count(m,store,item,req,root,NULL,NULL,false,movement,8,'عد فعلي')=result;
 ASSERT inventory.approve_stock_count(m,store,item,req,root,NULL,NULL,false,movement,8,'سبب آخر')='409'::jsonb;
 ASSERT inventory.approve_stock_count(m,store,item,gen_random_uuid(),root,NULL,NULL,false,movement,7,'عد فعلي')='409'::jsonb;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=root)=8;
 SELECT max(id) INTO movement FROM inventory.movements WHERE stock_id=root;
 result:=inventory.count_central_stock(m,store,item,legacy,root,movement,8);
 ASSERT inventory.approve_stock_count(m,store,item,legacy,root,NULL,NULL,false,movement,8,NULL)=result;
 ASSERT inventory.approve_stock_count(m,store,item,legacy,root,NULL,NULL,false,movement,8,'عد فعلي')='409'::jsonb;
 result:=inventory.approve_stock_count(m,store,item,gen_random_uuid(),root,NULL,NULL,false,movement,8,'مطابق للجرد');
 ASSERT result->>'differenceQty'='0';
 ASSERT inventory.approve_stock_count(m,store,item,gen_random_uuid(),root,NULL,NULL,false,movement,7,'عد فعلي')='409'::jsonb;
 SELECT revision INTO rev FROM catalog.store_items WHERE id=item;
 PERFORM inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'to_branch',3,rev);
 SELECT id INTO located FROM inventory.stock WHERE parent_stock_id=root AND branch_id=branch;
 SELECT max(id) INTO movement FROM inventory.movements WHERE stock_id=located;
 result:=inventory.approve_stock_count(m,store,item,gen_random_uuid(),located,branch,NULL,false,movement,2,'تالف');
 ASSERT result->>'differenceQty'='-1' AND result->>'branchId'=branch::text;
 SELECT max(id) INTO movement FROM inventory.movements WHERE stock_id=located;
 result:=inventory.approve_stock_count(m,store,item,gen_random_uuid(),located,NULL,NULL,true,movement,1,'تالف');
 ASSERT result->>'differenceQty'='-1' AND result->>'reason'='تالف';
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=located)=1;
 ASSERT (SELECT count(*) FROM inventory.count_approvals WHERE actor_id=1987402)=4;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','inventory.approve_stock_count(uuid,bigint,bigint,uuid,uuid,uuid,uuid,boolean,bigint,integer,text)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','inventory.count_central_stock(uuid,bigint,bigint,uuid,uuid,bigint,integer)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','inventory.count_branch_stock(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','inventory.count_stock_lot(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.count_approvals','SELECT,INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
