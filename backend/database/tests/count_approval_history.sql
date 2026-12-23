\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1987501),(1987502),(1987503);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19875010-0000-4000-8000-000000000001',1987501),
 ('19875020-0000-4000-8000-000000000001',1987502),
 ('19875030-0000-4000-8000-000000000001',1987503);
INSERT INTO operators.operators(id,person_id,state) VALUES (1987501,1987501,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (1987502,1987502,'active'),(1987503,1987503,'active');
DO $$
DECLARE op uuid:='19875010-0000-4000-8000-000000000001';
 m uuid:='19875020-0000-4000-8000-000000000001'; other uuid:='19875030-0000-4000-8000-000000000001';
 store bigint; item bigint; shared bigint; city bigint; area bigint; root uuid; located uuid;
 branch uuid:=gen_random_uuid(); rev bigint; movement bigint; page jsonb; older jsonb; before_count bigint; i integer;
BEGIN
 city:=geography.create_city(op,'YE','مدينة سجل الجرد');
 area:=geography.create_service_area(op,city,'منطقة سجل الجرد');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر سجل الجرد');
 PERFORM merchants.save_draft(m,store,1,'متجر سجل الجرد','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع الجرد','شارع',area,true);
 item:=catalog.create_item(m,store,gen_random_uuid(),'صنف الجرد','قطعة',100,'YER',10,true);
 shared:=catalog.create_shared_offer(m,store,item,gen_random_uuid(),1,120,'YER',true);
 SELECT stock_id INTO root FROM catalog.store_items WHERE id=item;
 page:=inventory.owner_count_approval_history(m,store,item,root,NULL);
 ASSERT page->'entries'='[]'::jsonb AND page->'next'='null'::jsonb;
 FOR i IN 1..22 LOOP
  SELECT max(id) INTO movement FROM inventory.movements WHERE stock_id=root;
  page:=inventory.approve_stock_count(m,store,CASE WHEN i%2=0 THEN shared ELSE item END,
    gen_random_uuid(),root,NULL,NULL,false,movement,10,'سبب الجرد '||i);
  ASSERT page->>'differenceQty'='0';
 END LOOP;
 SELECT count(*) INTO before_count FROM inventory.movements;
 page:=inventory.owner_count_approval_history(m,store,item,root,NULL);
 ASSERT jsonb_array_length(page->'entries')=20 AND page->>'next' IS NOT NULL;
 ASSERT page->'entries'->0->>'reason'='سبب الجرد 22' AND page->'entries'->0->>'approvedBy'='1987502';
 older:=inventory.owner_count_approval_history(m,store,shared,root,(page->>'next')::bigint);
 ASSERT jsonb_array_length(older->'entries')=2 AND older->'next'='null'::jsonb;
 ASSERT older->>'itemId'=shared::text AND older->'entries'->1->>'reason'='سبب الجرد 1';
 ASSERT inventory.owner_count_approval_history(other,store,item,root,NULL)='404'::jsonb;
 ASSERT inventory.owner_count_approval_history(m,store,item,gen_random_uuid(),NULL)='404'::jsonb;
 ASSERT inventory.owner_count_approval_history(m,store,item,root,0)='400'::jsonb;
 ASSERT (SELECT count(*) FROM inventory.movements)=before_count;
 SELECT revision INTO rev FROM catalog.store_items WHERE id=item;
 PERFORM inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'to_branch',3,rev);
 SELECT id INTO located FROM inventory.stock WHERE parent_stock_id=root AND branch_id=branch;
 SELECT max(id) INTO movement FROM inventory.movements WHERE stock_id=located;
 PERFORM inventory.approve_stock_count(m,store,item,gen_random_uuid(),located,branch,NULL,false,movement,2,'تالف الفرع');
 page:=inventory.owner_count_approval_history(m,store,shared,located,NULL);
 ASSERT jsonb_array_length(page->'entries')=1 AND page->'entries'->0->>'differenceQty'='-1';
 ASSERT page->'entries'->0->>'reason'='تالف الفرع';
 ASSERT inventory.owner_count_approval_history(other,store,shared,located,NULL)='404'::jsonb;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','inventory.owner_count_approval_history(uuid,bigint,bigint,uuid,bigint)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.count_approvals','SELECT,INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
