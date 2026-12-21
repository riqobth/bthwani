\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96701),(96702),(96703);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96701000-0000-4000-8000-000000000001',96701),
 ('96702000-0000-4000-8000-000000000002',96702),
 ('96703000-0000-4000-8000-000000000003',96703);
INSERT INTO operators.operators(id,person_id,state) VALUES (96701,96701,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96702,96702,'active'),(96703,96703,'active');
DO $$
DECLARE op uuid:='96701000-0000-4000-8000-000000000001'; m uuid:='96702000-0000-4000-8000-000000000002';
 other uuid:='96703000-0000-4000-8000-000000000003'; req uuid:=gen_random_uuid();
 store bigint; i bigint; j bigint; supplier uuid; lines jsonb; batch jsonb; again jsonb; first jsonb;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الدفعة');
 PERFORM merchants.save_draft(m,store,1,'متجر الدفعة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 i:=catalog.create_item(m,store,gen_random_uuid(),'صنف ١','قطعة',0,'YER',10,true);
 j:=catalog.create_item(m,store,gen_random_uuid(),'صنف ٢','قطعة',0,'YER',10,true);
 supplier:=(inventory.create_supplier(m,store,gen_random_uuid(),'المورد')->>'id')::uuid;
 lines:=jsonb_build_array(jsonb_build_object('itemId',i,'quantity',3),jsonb_build_object('itemId',j,'quantity',5));
 ASSERT inventory.create_purchase_batch(other,store,req,supplier,lines)='404'::jsonb;
 ASSERT inventory.create_purchase_batch(m,store,req,supplier,jsonb_build_array(lines->0,lines->0))='400'::jsonb;
 ASSERT inventory.create_purchase_batch(m,store,gen_random_uuid(),supplier,
  jsonb_build_array(lines->0,jsonb_build_object('itemId',9007199254740991,'quantity',1)))='404'::jsonb;
 ASSERT NOT EXISTS(SELECT FROM inventory.purchase_orders WHERE store_id=store);
 ASSERT NOT EXISTS(SELECT FROM inventory.purchase_batches WHERE store_id=store);
 batch:=inventory.create_purchase_batch(m,store,req,supplier,lines);
 ASSERT jsonb_array_length(batch->'lines')=2;
 again:=inventory.create_purchase_batch(m,store,req,supplier,jsonb_build_array(lines->1,lines->0));
 ASSERT again=batch;
 ASSERT inventory.create_purchase_batch(m,store,req,supplier,jsonb_build_array(lines->0))='409'::jsonb;
 first:=batch->'lines'->0;
 PERFORM inventory.receive_purchase_order(m,store,(first->>'itemId')::bigint,(first->>'orderId')::uuid,
  gen_random_uuid(),(first->>'stockId')::uuid,NULL,1,'partial');
 ASSERT inventory.purchase_batch_page(m,store,NULL)->0->'lines'->0->>'received'='1';
 ASSERT inventory.create_purchase_batch(m,store,req,supplier,lines)=batch;
 PERFORM inventory.cancel_purchase_order(m,store,(first->>'itemId')::bigint,(first->>'orderId')::uuid,
  gen_random_uuid(),(first->>'stockId')::uuid,2);
 ASSERT inventory.purchase_batch_page(m,store,NULL)->0->'lines'->0->>'cancelled'='2';
 ASSERT inventory.purchase_batch_page(m,store,NULL)->0->'lines'->0->>'received'='1';
 ASSERT inventory.purchase_batch_page(m,store,NULL)->0->'lines'->1->>'cancelled'='0';
 ASSERT inventory.create_purchase_batch(m,store,req,supplier,lines)=batch;
 ASSERT inventory.purchase_batch_page(other,store,NULL)='404'::jsonb;
 PERFORM inventory.set_supplier_active(m,store,supplier,1,false);
 ASSERT inventory.create_purchase_batch(m,store,gen_random_uuid(),supplier,lines)='409'::jsonb;
 ASSERT inventory.create_purchase_batch(m,store,req,supplier,lines)=batch;
 PERFORM inventory.cancel_purchase_order(m,store,(first->>'itemId')::bigint,(first->>'orderId')::uuid,
  gen_random_uuid(),(first->>'stockId')::uuid,2);
 ASSERT inventory.purchase_batch_page(m,store,NULL)->0->'lines'->0->>'cancelled'='2';
 ASSERT inventory.purchase_batch_page(m,store,NULL)->0->'lines'->0->>'received'='1';
 ASSERT inventory.purchase_batch_page(m,store,NULL)->0->'lines'->1->>'cancelled'='0';
 ASSERT inventory.create_purchase_batch(m,store,req,supplier,lines)=batch;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_batches','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','inventory.purchase_batch_lines','SELECT,INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
