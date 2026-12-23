\set ON_ERROR_STOP on
BEGIN;
INSERT INTO identity.people(id) VALUES (924071),(924072),(924073),(924074);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92407100-0000-4000-8000-000000000001',924071),('92407200-0000-4000-8000-000000000002',924072),
 ('92407300-0000-4000-8000-000000000003',924073);
INSERT INTO operators.operators(id,person_id,state) VALUES (924071,924071,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (924072,924072,'active'),(924073,924073,'active');
DO $$
DECLARE op uuid:='92407100-0000-4000-8000-000000000001'; m uuid:='92407200-0000-4000-8000-000000000002';
 other uuid:='92407300-0000-4000-8000-000000000003'; store bigint; item bigint; city bigint; area bigint;
 stock uuid; branch uuid:=gen_random_uuid(); bs uuid; po uuid; a uuid; b uuid; basis bigint; req uuid:=gen_random_uuid();
 page jsonb; result jsonb; rev bigint; order_key bigint:=9240701;
BEGIN
 city:=geography.create_city(op,'YE','مدينة الجرد'); area:=geography.create_service_area(op,city,'منطقة الجرد');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الجرد');
 PERFORM merchants.save_draft(m,store,1,'متجر الجرد','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'صنف جرد','قطعة',100,'YER',1,true);
 SELECT stock_id INTO stock FROM catalog.store_items WHERE id=item;
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع','شارع',area,true);
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',5)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,2,'a','A',current_date+10);
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,3,'b','B',current_date+20);
 SELECT id INTO a FROM inventory.stock_lots WHERE root_stock_id=stock AND code='A';
 SELECT id INTO b FROM inventory.stock_lots WHERE root_stock_id=stock AND code='B';
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(order_key,gen_random_uuid(),924074,store,'pending','YER',0);
 PERFORM inventory.reserve(order_key,stock,'قطعة',2);
END;
$$;
COMMIT;
