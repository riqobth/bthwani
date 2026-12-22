\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (924021),(924022),(924023);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92402100-0000-4000-8000-000000000001',924021),('92402200-0000-4000-8000-000000000002',924022),
 ('92402300-0000-4000-8000-000000000003',924023);
INSERT INTO operators.operators(id,person_id,state) VALUES (924021,924021,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (924022,924022,'active'),(924023,924023,'active');
DO $$
DECLARE op uuid:='92402100-0000-4000-8000-000000000001'; m uuid:='92402200-0000-4000-8000-000000000002';
 other uuid:='92402300-0000-4000-8000-000000000003'; store bigint; item bigint; city bigint; area bigint;
 stock uuid; branch uuid:=gen_random_uuid(); branch_stock uuid; po uuid; a uuid; b uuid; ship uuid;
 req uuid:=gen_random_uuid(); res jsonb; page jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة الشحنة');
 area:=geography.create_service_area(op,city,'منطقة الشحنة');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الشحنة');
 PERFORM merchants.save_draft(m,store,1,'متجر الشحنة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'منتج الشحنة','قطعة',0,'YER',1,true);
 SELECT stock_id INTO stock FROM catalog.store_items WHERE id=item;
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع','شارع',area,true);
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',5)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,2,'a','A',current_date+10);
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,3,'b','B',current_date+20);
 SELECT id INTO a FROM inventory.stock_lots WHERE root_stock_id=stock AND code='A';
 SELECT id INTO b FROM inventory.stock_lots WHERE root_stock_id=stock AND code='B';
 res:=inventory.record_stock_shipment(m,store,item,gen_random_uuid(),NULL,stock,branch,'dispatch',6,'ship');
 ship:=(res->>'id')::uuid;
 ASSERT inventory.owner_shipment_lot_page(other,store,item,ship,NULL)='404'::jsonb;
 page:=inventory.owner_shipment_lot_page(m,store,item,ship,NULL);
 ASSERT (page->>'untracked')::integer=1 AND jsonb_array_length(page->'lots')=2;
 ASSERT inventory.record_stock_shipment_lot(m,store,item,gen_random_uuid(),ship,NULL,NULL,'receive',1,'ambiguous',NULL,false)='409'::jsonb;
 res:=inventory.record_stock_shipment_lot(m,store,item,req,ship,NULL,NULL,'receive',1,'receive',b,false);
 ASSERT jsonb_typeof(res)='object';
 ASSERT inventory.record_stock_shipment_lot(m,store,item,req,ship,NULL,NULL,'receive',1,'receive',b,false)=res;
 ASSERT inventory.record_stock_shipment_lot(m,store,item,req,ship,NULL,NULL,'receive',1,'receive',a,false)='409'::jsonb;
 ASSERT inventory.record_stock_shipment_lot(other,store,item,gen_random_uuid(),ship,NULL,NULL,'loss',1,'loss',a,false)='404'::jsonb;
 ASSERT jsonb_typeof(inventory.record_stock_shipment_lot(m,store,item,gen_random_uuid(),ship,NULL,NULL,'loss',1,'loss',a,false))='object';
 ASSERT jsonb_typeof(inventory.record_stock_shipment_lot(m,store,item,gen_random_uuid(),ship,NULL,NULL,'return',1,'return',NULL,true))='object';
 SELECT s.id INTO branch_stock FROM inventory.stock s WHERE s.parent_stock_id=stock AND s.branch_id=branch;
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=branch_stock AND lot_id=b)=1;
 ASSERT (SELECT coalesce(sum(quantity),0) FROM inventory.stock_lot_balances WHERE stock_id=branch_stock AND lot_id=a)=0;
 ASSERT (SELECT quantity FROM inventory.shipment_lot_balances WHERE shipment_id=ship AND lot_id=a)=1;
 ASSERT (SELECT quantity FROM inventory.shipment_lot_balances WHERE shipment_id=ship AND lot_id=b)=2;
 ASSERT (SELECT count(*) FROM jsonb_array_elements(inventory.shipment_events(m,store,item,ship,NULL)) e WHERE e->>'lotId'=b::text)=1;
 ASSERT inventory.record_stock_shipment_lot(m,store,item,gen_random_uuid(),ship,NULL,NULL,'loss',2,'excess',a,false)='409'::jsonb;
 ASSERT inventory.record_stock_shipment_lot(m,store,item,gen_random_uuid(),ship,NULL,NULL,'loss',1,'invalid',a,true)='400'::jsonb;
END;
$$;
ROLLBACK;
