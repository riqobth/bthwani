\set ON_ERROR_STOP on
BEGIN;
INSERT INTO identity.people(id) VALUES (924031),(924032),(924033);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92403100-0000-4000-8000-000000000001',924031),('92403200-0000-4000-8000-000000000002',924032),
 ('92403300-0000-4000-8000-000000000003',924033);
INSERT INTO operators.operators(id,person_id,state) VALUES (924031,924031,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (924032,924032,'active'),(924033,924033,'active');
DO $$
DECLARE op uuid:='92403100-0000-4000-8000-000000000001'; m uuid:='92403200-0000-4000-8000-000000000002';
 other uuid:='92403300-0000-4000-8000-000000000003'; store bigint; item bigint; city bigint; area bigint;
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
 res:=inventory.record_stock_shipment(m,store,item,'92403100-0000-4000-8000-000000000010',NULL,stock,branch,'dispatch',6,'ship');
 ship:=(res->>'id')::uuid;
END;
$$;
COMMIT;
