\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96901),(96902),(96903),(96904);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96901000-0000-4000-8000-000000000001',96901),('96902000-0000-4000-8000-000000000002',96902),
 ('96903000-0000-4000-8000-000000000003',96903),('96904000-0000-4000-8000-000000000004',96904);
INSERT INTO operators.operators(id,person_id,state) VALUES (96901,96901,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96902,96902,'active'),(96903,96903,'active');
DO $$
DECLARE op uuid:='96901000-0000-4000-8000-000000000001'; m uuid:='96902000-0000-4000-8000-000000000002';
 other uuid:='96903000-0000-4000-8000-000000000003'; store bigint; item bigint; stock_key uuid; po uuid;
 order_key bigint:=9690101; old_lot uuid; new_lot uuid; rev bigint; before_qty integer;
BEGIN
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر الدفعات');
 PERFORM merchants.save_draft(m,store,1,'متجر الدفعات','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'حليب','قطعة',0,'YER',0,true);
 SELECT stock_id INTO stock_key FROM catalog.store_items WHERE id=item;
 po:=(inventory.create_purchase_order(m,store,item,gen_random_uuid(),'مورد',4)->>'id')::uuid;
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock_key,NULL,2,'a','A',current_date+10);
 PERFORM inventory.receive_purchase_lot(m,store,item,po,gen_random_uuid(),stock_key,NULL,2,'b','B',current_date+20);
 SELECT id INTO old_lot FROM inventory.stock_lots WHERE root_stock_id=stock_key AND code='A';
 SELECT id INTO new_lot FROM inventory.stock_lots WHERE root_stock_id=stock_key AND code='B';
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(order_key,gen_random_uuid(),96904,store,'pending','YER',0);
 PERFORM inventory.reserve(order_key,stock_key,'قطعة',2);
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=old_lot;
 SELECT revision INTO rev FROM commerce.orders WHERE id=order_key;
 SELECT available_qty INTO before_qty FROM inventory.stock WHERE id=stock_key;
 ASSERT commerce.transition_store_order(other,store,order_key,rev,'replace_expired_lots')<=0;
 ASSERT commerce.transition_store_order(m,store,order_key,rev,'accept')>0;
 ASSERT commerce.transition_store_order(m,store,order_key,rev+1,'mark_ready')<0;
 INSERT INTO fulfillment.captains(person_id,active) VALUES(96904,true);
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(order_key,96904,'authorized');
 ASSERT commerce.transition_store_order(m,store,order_key,rev+1,'replace_expired_lots')<0;
 BEGIN
  UPDATE fulfillment.deliveries SET stage='picked_up' WHERE order_id=order_key;
  RAISE EXCEPTION 'Expired stock was handed over';
 EXCEPTION WHEN SQLSTATE 'P0421' THEN NULL;
 END;
 -- A later expiry must not block delivery after custody has transferred.
 BEGIN
  UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+1 WHERE id=old_lot;
  UPDATE fulfillment.deliveries SET stage='picked_up' WHERE order_id=order_key;
  UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1 WHERE id=old_lot;
  UPDATE fulfillment.deliveries SET stage='delivered' WHERE order_id=order_key;
  RAISE EXCEPTION 'Rollback custody probe' USING ERRCODE='P0422';
 EXCEPTION WHEN SQLSTATE 'P0422' THEN NULL;
 END;
 DELETE FROM fulfillment.pickup_locations WHERE order_id=order_key;
 DELETE FROM fulfillment.deliveries WHERE order_id=order_key;
 UPDATE inventory.stock_lot_balances SET quantity=1 WHERE stock_id=stock_key AND lot_id=new_lot;
 ASSERT commerce.transition_store_order(m,store,order_key,rev+1,'replace_expired_lots')<0;
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock_key AND lot_id=new_lot)=1;
 ASSERT (SELECT count(*) FROM inventory.expired_hold_replacements WHERE order_id=order_key)=0;
 UPDATE inventory.stock_lot_balances SET quantity=2 WHERE stock_id=stock_key AND lot_id=new_lot;
 ASSERT commerce.transition_store_order(m,store,order_key,rev+1,'replace_expired_lots')=rev+2;
 ASSERT commerce.transition_store_order(m,store,order_key,rev+1,'replace_expired_lots')=rev+2;
 ASSERT (SELECT available_qty FROM inventory.stock WHERE id=stock_key)=before_qty;
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock_key AND lot_id=old_lot)=2;
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock_key AND lot_id=new_lot)=0;
 ASSERT (SELECT lots FROM inventory.reservation_lot_allocations WHERE order_id=order_key AND stock_id=stock_key)
  =jsonb_build_array(jsonb_build_object('lotId',new_lot,'quantity',2));
 ASSERT (SELECT count(*) FROM inventory.expired_hold_replacements WHERE order_id=order_key)=1;
 ASSERT commerce.transition_store_order(m,store,order_key,rev+2,'mark_ready')=rev+3;
 PERFORM inventory.finish_reservation(order_key,stock_key,'released');
 ASSERT (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock_key AND lot_id=new_lot)=2;
END;
$$;
ROLLBACK;
