\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97101),(97102),(97103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97101000-0000-4000-8000-000000000001',97101),
 ('97102000-0000-4000-8000-000000000001',97102),
 ('97103000-0000-4000-8000-000000000001',97103);
INSERT INTO operators.operators(id,person_id,state) VALUES (97101,97101,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97102,97102,'active'),(97103,97103,'active');
DO $$
DECLARE op uuid:='97101000-0000-4000-8000-000000000001';
 merchant uuid:='97102000-0000-4000-8000-000000000001';
 other uuid:='97103000-0000-4000-8000-000000000001';
 branch uuid:=gen_random_uuid(); dispatch uuid:=gen_random_uuid(); receive_key uuid:=gen_random_uuid();
 store bigint; item bigint; city bigint; area bigint; stock_key uuid; located uuid; p jsonb; received jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة الشحن');
 area:=geography.create_service_area(op,city,'منطقة الشحن');
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر الشحن');
 PERFORM merchants.save_draft(merchant,store,1,'متجر الشحن','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف الشحن','قطعة',0,'YER',10,true);
 PERFORM merchants.save_store_branch(merchant,store,branch,0,'فرع الشحن','شارع الفرع',area,true);
 SELECT stock_id INTO stock_key FROM catalog.store_items WHERE id=item;
 ASSERT inventory.record_stock_shipment(other,store,item,dispatch,NULL,stock_key,branch,'dispatch',6,'shipment-1')='404'::jsonb;
 ASSERT inventory.record_stock_shipment(merchant,store,item,gen_random_uuid(),NULL,stock_key,branch,'dispatch',11,'too-many')='409'::jsonb;
 p:=inventory.record_stock_shipment(merchant,store,item,dispatch,NULL,stock_key,branch,'dispatch',6,'shipment-1');
 ASSERT p->>'id'=dispatch::text AND p->>'received'='0';
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=stock_key)=4;
 BEGIN
  UPDATE inventory.stock SET unit='صندوق' WHERE id=stock_key;
  ASSERT false,'outstanding shipment prevents unit change';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT NOT EXISTS(SELECT FROM inventory.stock WHERE parent_stock_id=stock_key AND branch_id=branch);
 ASSERT inventory.record_stock_shipment(merchant,store,item,dispatch,NULL,stock_key,branch,'dispatch',6,'shipment-1')=p;
 ASSERT inventory.record_stock_shipment(merchant,store,item,dispatch,NULL,stock_key,branch,'dispatch',5,'shipment-1')='409'::jsonb;
 ASSERT inventory.shipment_page(merchant,store,item,NULL)->0=p;
 received:=inventory.record_stock_shipment(merchant,store,item,receive_key,dispatch,NULL,NULL,'receive',2,'arrival-1');
 ASSERT received->>'received'='2';
 ASSERT inventory.record_stock_shipment(merchant,store,item,receive_key,dispatch,NULL,NULL,'receive',2,'arrival-1')=received;
 SELECT id INTO located FROM inventory.stock WHERE parent_stock_id=stock_key AND branch_id=branch;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=located)=2;
 ASSERT inventory.record_stock_shipment(merchant,store,item,gen_random_uuid(),dispatch,NULL,NULL,'receive',5,'arrival-2')='409'::jsonb;
 p:=inventory.record_stock_shipment(merchant,store,item,gen_random_uuid(),dispatch,NULL,NULL,'return',1,'returned');
 ASSERT p->>'returned'='1' AND (SELECT available_qty FROM inventory.stock WHERE id=stock_key)=5;
 p:=inventory.record_stock_shipment(merchant,store,item,gen_random_uuid(),dispatch,NULL,NULL,'loss',3,'فرق الشحن');
 ASSERT p->>'lost'='3' AND (SELECT available_qty FROM inventory.stock WHERE id=stock_key)=5;
 ASSERT inventory.record_stock_shipment(merchant,store,item,gen_random_uuid(),dispatch,NULL,NULL,'loss',1,'فرق آخر')='409'::jsonb;
 ASSERT (SELECT count(*) FROM inventory.movements WHERE shipment_event_id IS NOT NULL)=3;
 ASSERT inventory.shipment_page(other,store,item,NULL)='404'::jsonb;
 ASSERT inventory.shipment_events(other,store,item,dispatch,NULL)='404'::jsonb;
 ASSERT jsonb_array_length(inventory.shipment_events(merchant,store,item,dispatch,NULL))=4;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(inventory.shipment_events(merchant,store,item,dispatch,NULL)) e
  WHERE e->>'action'='loss' AND e->>'reference'='فرق الشحن');
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','inventory.stock_shipments','SELECT,INSERT,UPDATE,DELETE');
 ASSERT has_function_privilege('scope_runtime','inventory.record_stock_shipment(uuid,bigint,bigint,uuid,uuid,uuid,uuid,text,integer,text)','EXECUTE');
END $$;
ROLLBACK;
