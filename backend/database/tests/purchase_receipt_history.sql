\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1987601),(1987602),(1987603);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19876010-0000-4000-8000-000000000001',1987601),
 ('19876020-0000-4000-8000-000000000001',1987602),
 ('19876030-0000-4000-8000-000000000001',1987603);
INSERT INTO operators.operators(id,person_id,state) VALUES (1987601,1987601,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (1987602,1987602,'active'),(1987603,1987603,'active');
DO $$
DECLARE op uuid:='19876010-0000-4000-8000-000000000001';
 m uuid:='19876020-0000-4000-8000-000000000001'; other uuid:='19876030-0000-4000-8000-000000000001';
 store bigint; item bigint; tracked bigint; city bigint; area bigint; root uuid; lotroot uuid; order_id uuid; lot_order uuid;
 branch uuid:=gen_random_uuid(); first_page jsonb; second_page jsonb; result jsonb; lot_request uuid:=gen_random_uuid();
 cursor_key uuid; before_count bigint; i integer;
BEGIN
 city:=geography.create_city(op,'YE','مدينة سجل الاستلام');
 area:=geography.create_service_area(op,city,'منطقة سجل الاستلام');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر سجل الاستلام');
 PERFORM merchants.save_draft(m,store,1,'متجر سجل الاستلام','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع الاستلام','شارع',area,true);
 item:=catalog.create_item(m,store,gen_random_uuid(),'صنف الاستلام','قطعة',100,'YER',0,true);
 SELECT stock_id INTO root FROM catalog.store_items WHERE id=item;
 order_id:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',102)->>'id')::uuid;
 ASSERT inventory.purchase_receipt_page(m,store,item,order_id,NULL)='[]'::jsonb;
 FOR i IN 1..100 LOOP
  result:=inventory.receive_purchase_order(m,store,item,order_id,gen_random_uuid(),root,NULL,1,'تسليم '||i);
  ASSERT jsonb_typeof(result)='object';
 END LOOP;
 result:=inventory.receive_purchase_order(m,store,item,order_id,gen_random_uuid(),root,branch,1,'تسليم الفرع');
 ASSERT result->>'branchId'=branch::text;
 SELECT count(*) INTO before_count FROM inventory.movements;
 first_page:=inventory.purchase_receipt_page(m,store,item,order_id,NULL);
 ASSERT jsonb_array_length(first_page)=100;
 cursor_key:=(first_page->99->>'requestId')::uuid;
 second_page:=inventory.purchase_receipt_page(m,store,item,order_id,cursor_key);
 ASSERT jsonb_array_length(second_page)=1;
 ASSERT (first_page||second_page) @> jsonb_build_array(jsonb_build_object('branchId',branch,'branchName','فرع الاستلام','reference','تسليم الفرع'));
 ASSERT inventory.purchase_receipt_page(other,store,item,order_id,NULL)='404'::jsonb;
 ASSERT inventory.purchase_receipt_page(m,store,item,order_id,gen_random_uuid())='404'::jsonb;
 ASSERT inventory.purchase_receipt_page(m,store,item+999999,order_id,NULL)='404'::jsonb;
 tracked:=catalog.create_item(m,store,gen_random_uuid(),'صنف الدفعات','قطعة',100,'YER',0,true);
 SELECT stock_id INTO lotroot FROM catalog.store_items WHERE id=tracked;
 lot_order:=(inventory.create_purchase_order(m,store,tracked,gen_random_uuid(),'مورد',2)->>'id')::uuid;
 result:=inventory.receive_purchase_lot(m,store,tracked,lot_order,lot_request,lotroot,NULL,2,'دفعة','A',current_date+10);
 first_page:=inventory.purchase_receipt_page(m,store,tracked,lot_order,NULL);
 ASSERT first_page->0->>'lotCode'='A' AND first_page->0->>'expiresOn' IS NOT NULL;
 ASSERT inventory.purchase_receipt_page(m,store,item,order_id,lot_request)='404'::jsonb;
 SELECT count(*) INTO before_count FROM inventory.movements;
 PERFORM inventory.purchase_receipt_page(m,store,tracked,lot_order,NULL);
 ASSERT (SELECT count(*) FROM inventory.movements)=before_count;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','inventory.purchase_receipt_page(uuid,bigint,bigint,uuid,uuid)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.stock_receipts','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_order_receipts','SELECT,INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
