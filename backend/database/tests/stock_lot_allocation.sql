\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96801),(96802),(96803),(96804);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96801000-0000-4000-8000-000000000001',96801),('96802000-0000-4000-8000-000000000002',96802),
 ('96803000-0000-4000-8000-000000000003',96803),('96804000-0000-4000-8000-000000000004',96804);
INSERT INTO operators.operators(id,person_id,state) VALUES (96801,96801,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96802,96802,'active'),(96803,96803,'active');
DO $$
DECLARE op uuid:='96801000-0000-4000-8000-000000000001'; m uuid:='96802000-0000-4000-8000-000000000002';
 other uuid:='96803000-0000-4000-8000-000000000003'; store bigint; item bigint; city bigint; area bigint;
 stock uuid; branch uuid:=gen_random_uuid(); branch_stock uuid; po uuid; lot_a uuid; lot_b uuid; order_id bigint:=9680101;
 shipment uuid; result jsonb; req uuid:=gen_random_uuid(); revision bigint;
BEGIN
 city:=geography.create_city(op,'YE','مدينة المخزون');
 area:=geography.create_service_area(op,city,'منطقة المخزون');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الدفعات');
 PERFORM merchants.save_draft(m,store,1,'متجر الدفعات','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',0,'YER',1,true);
 SELECT stock_id INTO stock FROM catalog.store_items WHERE id=item;
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع','شارع',area,true);
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',6)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,4,'a','A',current_date+10);
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,2,'b','B',current_date+20);
 SELECT id INTO lot_a FROM inventory.stock_lots WHERE root_stock_id=stock AND code='A';
 SELECT id INTO lot_b FROM inventory.stock_lots WHERE root_stock_id=stock AND code='B';
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=lot_a;
 ASSERT inventory.saleable_lot_qty(stock,7)=3;
 ASSERT (SELECT stock_qty FROM catalog.public_store_items WHERE id=item)=3;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(order_id,gen_random_uuid(),96804,store,'pending','YER',0);
 BEGIN
  PERFORM inventory.reserve(order_id,stock,'قطعة',4);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 PERFORM inventory.reserve(order_id,stock,'قطعة',3);
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock AND lot_id=lot_a)=4;
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock AND lot_id=lot_b)=0;
 PERFORM inventory.finish_reservation(order_id,stock,'released');
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock AND lot_id=lot_b)=2;
 -- A lot can expire while held. Releasing restores the same lot, which must
 -- remain unavailable for a new reservation until explicitly reconciled.
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(order_id+1,gen_random_uuid(),96804,store,'pending','YER',0),
       (order_id+2,gen_random_uuid(),96804,store,'pending','YER',0);
 PERFORM inventory.reserve(order_id+1,stock,'قطعة',2);
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=lot_b;
 ASSERT (SELECT status FROM commerce.orders WHERE id=order_id+1)='pending';
 ASSERT (SELECT a.lots FROM inventory.reservation_lot_allocations a WHERE a.order_id=9680102 AND a.stock_id=stock)
  =jsonb_build_array(jsonb_build_object('lotId',lot_b,'quantity',2));
 PERFORM inventory.finish_reservation(order_id+1,stock,'released');
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock AND lot_id=lot_b)=2;
 ASSERT inventory.saleable_lot_qty(stock,7)=1;
 BEGIN
  PERFORM inventory.reserve(order_id+2,stock,'قطعة',2);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 UPDATE inventory.stock_lots SET expires_on=current_date+20 WHERE id=lot_b;
 SELECT i.revision INTO revision FROM catalog.store_items i WHERE id=item;
 result:=inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'to_branch',2,revision);
 ASSERT jsonb_typeof(result)='object';
 SELECT s.id INTO branch_stock FROM inventory.stock s WHERE s.parent_stock_id=stock AND s.branch_id=branch;
 ASSERT (SELECT sum(quantity) FROM inventory.stock_lot_balances WHERE stock_id=branch_stock)=2;
 SELECT i.revision INTO revision FROM catalog.store_items i WHERE id=item;
 PERFORM inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'from_branch',1,revision);
 ASSERT (SELECT sum(quantity) FROM inventory.stock_lot_balances WHERE stock_id=branch_stock)=1;
 result:=inventory.record_stock_shipment(m,store,item,gen_random_uuid(),NULL,stock,branch,'dispatch',2,'ship');
 ASSERT jsonb_typeof(result)='object'; shipment:=(result->>'id')::uuid;
 PERFORM inventory.record_stock_shipment(m,store,item,gen_random_uuid(),shipment,NULL,NULL,'receive',1,'received');
 PERFORM inventory.record_stock_shipment(m,store,item,gen_random_uuid(),shipment,NULL,NULL,'loss',1,'lost');
 ASSERT (SELECT coalesce(sum(quantity),0) FROM inventory.shipment_lot_balances WHERE shipment_id=shipment)=0;
 ASSERT inventory.owner_stock_lot_page(other,store,item,NULL)='404'::jsonb;
 ASSERT inventory.adjust_stock_lot(other,store,item,req,stock,lot_a,1,1,'expired')='404'::jsonb;
 SELECT quantity INTO revision FROM inventory.stock_lot_balances WHERE stock_id=stock AND lot_id=lot_a;
 result:=inventory.adjust_stock_lot(m,store,item,req,stock,lot_a,revision::integer,1,'expired');
 ASSERT jsonb_typeof(result)='object';
 ASSERT inventory.adjust_stock_lot(m,store,item,req,stock,lot_a,revision::integer,1,'expired')=result;
 ASSERT inventory.adjust_stock_lot(m,store,item,req,stock,lot_a,revision::integer,1,'damaged')='409'::jsonb;
 BEGIN
  PERFORM inventory.recount_available(stock,'قطعة',0);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 ASSERT NOT has_table_privilege('scope_runtime','inventory.stock_lot_balances','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
