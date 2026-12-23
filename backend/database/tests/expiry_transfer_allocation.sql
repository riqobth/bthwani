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
 -- A later eligible lot must remain behind B in expiry order.
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',1)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock,NULL,1,'c','C',current_date+30);

 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=lot_a;
 -- Eligible tracked and untracked stock must move before expired stock.
 BEGIN
  SELECT i.revision INTO revision FROM catalog.store_items i WHERE id=item;
  result:=inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'to_branch',4,revision);
  ASSERT jsonb_typeof(result)='object';
  SELECT s.id INTO branch_stock FROM inventory.stock s WHERE s.parent_stock_id=stock AND s.branch_id=branch;
  ASSERT inventory.saleable_lot_qty(branch_stock,4)=4,'Untracked saleable stock must precede expired lots';
  RAISE EXCEPTION 'Rollback transfer probe' USING ERRCODE='P0430';
 EXCEPTION WHEN SQLSTATE 'P0430' THEN NULL;
 END;
 BEGIN
  result:=inventory.record_stock_shipment(m,store,item,gen_random_uuid(),NULL,stock,branch,'dispatch',4,'probe');
  ASSERT jsonb_typeof(result)='object';
  shipment:=(result->>'id')::uuid;
  ASSERT (SELECT coalesce(sum(quantity),0) FROM inventory.shipment_lot_balances
   WHERE shipment_id=shipment)=3,'Dispatch must retain the untracked saleable quantity';
  RAISE EXCEPTION 'Rollback shipment probe' USING ERRCODE='P0430';
 EXCEPTION WHEN SQLSTATE 'P0430' THEN NULL;
 END;
 SELECT i.revision INTO revision FROM catalog.store_items i WHERE id=item;
 result:=inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'to_branch',2,revision);
 ASSERT jsonb_typeof(result)='object';
 SELECT s.id INTO branch_stock FROM inventory.stock s WHERE s.parent_stock_id=stock AND s.branch_id=branch;
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=branch_stock AND lot_id=lot_b)=2,
  'Transfer must prioritize eligible lots';
 ASSERT inventory.saleable_lot_qty(branch_stock,2)=2;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=lot_b;
 ASSERT inventory.saleable_lot_qty(branch_stock,2)=0;
 SELECT i.revision INTO revision FROM catalog.store_items i WHERE id=item;
 PERFORM inventory.transfer_branch_stock(m,store,item,gen_random_uuid(),branch,'from_branch',2,revision);
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock AND lot_id=lot_b)=2;
 ASSERT inventory.saleable_lot_qty(stock,8)=2;
 -- Restore eligibility to B and exercise the shipment path through the same allocator.
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+10 WHERE id=lot_b;
 result:=inventory.record_stock_shipment(m,store,item,gen_random_uuid(),NULL,stock,branch,'dispatch',2,'ship');
 ASSERT jsonb_typeof(result)='object'; shipment:=(result->>'id')::uuid;
 ASSERT (SELECT quantity FROM inventory.shipment_lot_balances WHERE shipment_id=shipment AND lot_id=lot_b)=2,
  'Dispatch must prioritize eligible lots';
 PERFORM inventory.record_stock_shipment(m,store,item,gen_random_uuid(),shipment,NULL,NULL,'receive',2,'received');
 ASSERT inventory.saleable_lot_qty(branch_stock,2)=2;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=lot_b;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(order_id,gen_random_uuid(),96804,store,'pending','YER',0);
 BEGIN
  PERFORM inventory.reserve(order_id,branch_stock,'قطعة',1);
  ASSERT false,'Expired branch stock was reserved';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
END;
$$;
ROLLBACK;
