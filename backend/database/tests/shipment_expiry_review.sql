\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97301),(97302),(97303);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97301000-0000-4000-8000-000000000001',97301),('97302000-0000-4000-8000-000000000002',97302),
 ('97303000-0000-4000-8000-000000000003',97303);
INSERT INTO operators.operators(id,person_id,state) VALUES (97301,97301,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97302,97302,'active'),(97303,97303,'active');
DO $$
DECLARE op uuid:='97301000-0000-4000-8000-000000000001'; m uuid:='97302000-0000-4000-8000-000000000002';
 other uuid:='97303000-0000-4000-8000-000000000003'; store bigint; item bigint; other_item bigint; stock uuid;
 branch uuid:=gen_random_uuid(); city bigint; area bigint; po uuid; shipment uuid; lot uuid; page jsonb; cursor_id uuid;
BEGIN
 city:=geography.create_city(op,'YE','مدينة الشحنة');
 area:=geography.create_service_area(op,city,'منطقة الشحنة');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الشحنة');
 PERFORM merchants.save_draft(m,store,1,'متجر الشحنة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',100,'YER',0,true);
 other_item:=catalog.create_item(m,store,gen_random_uuid(),'خبز','قطعة',100,'YER',0,true);
 SELECT stock_id INTO stock FROM catalog.store_items WHERE id=item;
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع','شارع',area,true);
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',4)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,4,'a','A',current_date+10);
 shipment:=(inventory.record_stock_shipment(m,store,item,gen_random_uuid(),NULL,stock,branch,'dispatch',4,'ship')->>'id')::uuid;
 SELECT id INTO lot FROM inventory.stock_lots WHERE root_stock_id=stock AND code='A';
 ASSERT inventory.owner_shipment_expiry_review(m,store,item,shipment,NULL)->'lots'='[]'::jsonb;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=lot;
 ASSERT inventory.owner_shipment_expiry_review(other,store,item,shipment,NULL)='404'::jsonb;
 ASSERT inventory.owner_shipment_expiry_review(m,store,other_item,shipment,NULL)='404'::jsonb;
 page:=inventory.owner_shipment_expiry_review(m,store,item,shipment,NULL);
 ASSERT page->>'shipmentId'=shipment::text AND page->'lots'->0->>'quantity'='4';
 PERFORM inventory.record_stock_shipment(m,store,item,gen_random_uuid(),shipment,NULL,NULL,'receive',2,'received');
 ASSERT inventory.owner_shipment_expiry_review(m,store,item,shipment,NULL)->'lots'->0->>'quantity'='2';
 PERFORM inventory.record_stock_shipment(m,store,item,gen_random_uuid(),shipment,NULL,NULL,'loss',2,'lost');
 ASSERT inventory.owner_shipment_expiry_review(m,store,item,shipment,NULL)->'lots'='[]'::jsonb;
 -- Synthetic pagination over recorded balances tests the cursor independently of dispatch.
 INSERT INTO inventory.stock_lots(root_stock_id,code,expires_on,unit)
 SELECT stock,'page-'||n,timezone('Asia/Aden',clock_timestamp())::date-1,'قطعة' FROM generate_series(1,101) n;
 INSERT INTO inventory.shipment_lot_balances(shipment_id,lot_id,quantity)
 SELECT shipment,id,1 FROM inventory.stock_lots WHERE root_stock_id=stock AND code LIKE 'page-%';
 page:=inventory.owner_shipment_expiry_review(m,store,item,shipment,NULL);
 ASSERT jsonb_array_length(page->'lots')=100;
 cursor_id:=(page->>'next')::uuid;
 ASSERT cursor_id IS NOT NULL AND jsonb_array_length(inventory.owner_shipment_expiry_review(m,store,item,shipment,cursor_id)->'lots')=1;
 ASSERT NOT has_table_privilege('scope_runtime','inventory.shipment_lot_balances','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
