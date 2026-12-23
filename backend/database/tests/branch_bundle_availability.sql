\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1987301),(1987302),(1987303);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19873010-0000-4000-8000-000000000001',1987301),
 ('19873020-0000-4000-8000-000000000001',1987302),
 ('19873030-0000-4000-8000-000000000001',1987303);
INSERT INTO operators.operators(id,person_id,state) VALUES (1987301,1987301,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (1987302,1987302,'active'),(1987303,1987303,'active');
DO $$
DECLARE op uuid:='19873010-0000-4000-8000-000000000001';
 m uuid:='19873020-0000-4000-8000-000000000001'; other uuid:='19873030-0000-4000-8000-000000000001';
 branch uuid:=gen_random_uuid(); empty_branch uuid:=gen_random_uuid(); foreign_branch uuid:=gen_random_uuid();
 city bigint; area bigint; store bigint; other_store bigint; item bigint; shared bigint; extra bigint; rev bigint;
 root uuid; tracked_root uuid; purchase uuid; tracked bigint; items bigint[]; units integer[]:=ARRAY[2,1]; before_count bigint;
BEGIN
 city:=geography.create_city(op,'YE','مدينة تقدير الحزمة');
 area:=geography.create_service_area(op,city,'منطقة تقدير الحزمة');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر تقدير الحزمة');
 PERFORM merchants.save_draft(m,store,1,'متجر تقدير الحزمة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 other_store:=merchants.create_draft(other,gen_random_uuid(),'متجر آخر للتقدير');
 PERFORM merchants.save_draft(other,other_store,1,'متجر آخر للتقدير','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,other_store,2,'publish','');
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع التقدير','شارع',area,true);
 PERFORM merchants.save_store_branch(m,store,empty_branch,0,'فرع فارغ','شارع آخر',area,true);
 PERFORM merchants.save_store_branch(other,other_store,foreign_branch,0,'فرع آخر','شارع',area,true);
 item:=catalog.create_item(m,store,gen_random_uuid(),'مكوّن التقدير','قطعة',100,'YER',10,true);
 shared:=catalog.create_shared_offer(m,store,item,gen_random_uuid(),1,120,'YER',true);
 extra:=catalog.create_item(m,store,gen_random_uuid(),'مكوّن آخر','قطعة',100,'YER',5,true);
 SELECT stock_id,revision INTO root,rev FROM catalog.store_items WHERE id=item;
 PERFORM inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'to_branch',6,rev);
 items:=ARRAY[item,shared];
 SELECT count(*) INTO before_count FROM inventory.movements;
 ASSERT inventory.owner_bundle_availability(m,store,items,units)='{"maxBundles":1}'::jsonb;
 ASSERT inventory.owner_bundle_availability_at_location(m,store,items,units,branch)='{"maxBundles":2}'::jsonb;
 ASSERT inventory.owner_bundle_availability_at_location(m,store,items,units,empty_branch)='{"maxBundles":0}'::jsonb;
 ASSERT inventory.owner_bundle_availability_at_location(m,store,ARRAY[item,extra],units,branch)='{"maxBundles":0}'::jsonb;
 ASSERT inventory.owner_bundle_availability_at_location(m,store,items,units,foreign_branch)='404'::jsonb;
 ASSERT inventory.owner_bundle_availability_at_location(other,store,items,units,branch)='404'::jsonb;
 ASSERT inventory.owner_bundle_availability_at_location(m,store,ARRAY[item,extra+999999],units,branch)='409'::jsonb;
 ASSERT inventory.owner_bundle_availability_at_location(m,store,ARRAY[item,item],units,branch)='400'::jsonb;
 PERFORM merchants.save_store_branch(m,store,branch,1,'فرع التقدير','شارع',area,false);
 ASSERT inventory.owner_bundle_availability_at_location(m,store,items,units,branch)='409'::jsonb;
 ASSERT (SELECT count(*) FROM inventory.movements)=before_count;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=root)=4;
 PERFORM merchants.save_store_branch(m,store,branch,2,'فرع التقدير','شارع',area,true);
 tracked:=catalog.create_item(m,store,gen_random_uuid(),'مكوّن الدفعات','قطعة',100,'YER',0,true);
 SELECT stock_id INTO tracked_root FROM catalog.store_items WHERE id=tracked;
 purchase:=(inventory.create_purchase_order(m,store,tracked,gen_random_uuid(),'مورد',5)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,tracked,purchase,gen_random_uuid(),tracked_root,NULL,2,'a','A',current_date+10);
 PERFORM inventory.receive_purchase_lot(m,store,tracked,purchase,gen_random_uuid(),tracked_root,NULL,3,'b','B',current_date+20);
 SELECT revision INTO rev FROM catalog.store_items WHERE id=tracked;
 PERFORM inventory.transfer_branch_stock(m,store,tracked,gen_random_uuid(),branch,'to_branch',4,rev);
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1
  WHERE root_stock_id=tracked_root AND code='A';
 ASSERT inventory.owner_bundle_availability_at_location(m,store,ARRAY[tracked],ARRAY[1],branch)='{"maxBundles":2}'::jsonb;
 ASSERT inventory.owner_bundle_availability(m,store,ARRAY[tracked],ARRAY[1])='{"maxBundles":1}'::jsonb;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','inventory.stock','SELECT,INSERT,UPDATE,DELETE');
 ASSERT has_function_privilege('scope_runtime','inventory.owner_bundle_availability_at_location(uuid,bigint,bigint[],integer[],uuid)','EXECUTE');
END $$;
ROLLBACK;
