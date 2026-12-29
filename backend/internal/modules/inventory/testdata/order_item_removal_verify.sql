-- Run only in a disposable migrated database. All fixture changes roll back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (993001),(993002);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES (993001,'00000000-0000-4000-8000-000000993001',993001,993002,'accepted','USD',800),
       (993002,'00000000-0000-4000-8000-000000993002',993001,993002,'accepted','USD',400);
INSERT INTO catalog.store_skus(id,variant_id,store_id) VALUES
 ('00000000-0000-4000-8000-000000993021',993021,993002),
 ('00000000-0000-4000-8000-000000993022',993022,993002),
 ('00000000-0000-4000-8000-000000993023',993023,993002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty) VALUES
 ('00000000-0000-4000-8000-000000993011','00000000-0000-4000-8000-000000993021','unit',10),
 ('00000000-0000-4000-8000-000000993012','00000000-0000-4000-8000-000000993022','unit',4),
 ('00000000-0000-4000-8000-000000993013','00000000-0000-4000-8000-000000993023','unit',6);
INSERT INTO inventory.stock_lots(id,root_stock_id,code,unit) VALUES
 ('00000000-0000-4000-8000-000000993031','00000000-0000-4000-8000-000000993011','single','unit'),
 ('00000000-0000-4000-8000-000000993032','00000000-0000-4000-8000-000000993012','a','unit'),
 ('00000000-0000-4000-8000-000000993033','00000000-0000-4000-8000-000000993012','b','unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity) VALUES
 ('00000000-0000-4000-8000-000000993011','00000000-0000-4000-8000-000000993031',10),
 ('00000000-0000-4000-8000-000000993012','00000000-0000-4000-8000-000000993032',2),
 ('00000000-0000-4000-8000-000000993012','00000000-0000-4000-8000-000000993033',2);
INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
SELECT order_id,item_id,stock,stock,'Synthetic','unit',100,qty,100*qty FROM (VALUES
 (993001::bigint,993101::bigint,'00000000-0000-4000-8000-000000993011'::uuid,2),
 (993001,993102,'00000000-0000-4000-8000-000000993011',3),
 (993001,993107,'00000000-0000-4000-8000-000000993011',1),
 (993001,993103,'00000000-0000-4000-8000-000000993012',1),
 (993001,993104,'00000000-0000-4000-8000-000000993012',2),
 (993002,993105,'00000000-0000-4000-8000-000000993013',1),
 (993002,993106,'00000000-0000-4000-8000-000000993013',3)
) x(order_id,item_id,stock,qty);
SET LOCAL session_replication_role=origin;
SELECT inventory.reserve(993001,'00000000-0000-4000-8000-000000993011','unit',6);
SELECT inventory.reserve(993001,'00000000-0000-4000-8000-000000993012','unit',3);
SELECT inventory.reserve(993002,'00000000-0000-4000-8000-000000993013','unit',4);
INSERT INTO commerce.order_item_removal_proposals
 (id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
SELECT id,order_id,1,993002,items,'Unavailable',
 '{"newTotalMinor":1,"subtotalMinor":1,"discountMinor":0}'::jsonb FROM (VALUES
 ('00000000-0000-4000-8000-000000993041'::uuid,993001::bigint,ARRAY[993101::bigint]),
 ('00000000-0000-4000-8000-000000993042',993001,ARRAY[993103::bigint]),
 ('00000000-0000-4000-8000-000000993043',993001,ARRAY[993103::bigint,993104]),
 ('00000000-0000-4000-8000-000000993044',993002,ARRAY[993105::bigint]),
 ('00000000-0000-4000-8000-000000993045',993001,ARRAY[993102::bigint])
) x(id,order_id,items);
DO $$
DECLARE a uuid:='00000000-0000-4000-8000-000000993011';
 b uuid:='00000000-0000-4000-8000-000000993012';
 c uuid:='00000000-0000-4000-8000-000000993013';
 p uuid:='00000000-0000-4000-8000-000000993041';
BEGIN
 IF NOT inventory.apply_order_item_removal(993001,p,ARRAY[993101::bigint]) THEN
  RAISE EXCEPTION 'Shared stock partial removal failed'; END IF;
 IF NOT inventory.apply_order_item_removal(993001,p,ARRAY[993101::bigint])
  OR inventory.apply_order_item_removal(993001,p,ARRAY[993102::bigint])
  OR (SELECT quantity FROM inventory.reservations WHERE order_id=993001 AND stock_id=a)<>4
  OR (SELECT available_qty FROM inventory.stock WHERE id=a)<>4
  OR (SELECT (lots->0->>'quantity')::integer FROM inventory.reservation_lot_allocations WHERE order_id=993001 AND stock_id=a)<>4
  OR (SELECT count(*) FROM inventory.order_item_removal_adjustments WHERE proposal_id=p)<>1
 THEN RAISE EXCEPTION 'Partial removal, replay or lot accounting failed'; END IF;
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES(p,'00000000-0000-4000-8000-000000993051',993001,true,2);
 IF NOT inventory.apply_order_item_removal(993001,'00000000-0000-4000-8000-000000993045',ARRAY[993102::bigint])
 THEN RAISE EXCEPTION 'Subsequent removal rejected'; END IF;
 IF (SELECT quantity FROM inventory.reservations WHERE order_id=993001 AND stock_id=a)<>1
  OR (SELECT available_qty FROM inventory.stock WHERE id=a)<>4
 THEN RAISE EXCEPTION 'Subsequent removal did not use the remaining hold'; END IF;
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES('00000000-0000-4000-8000-000000993045','00000000-0000-4000-8000-000000993055',993001,true,3);
 IF inventory.apply_order_item_removal(993001,'00000000-0000-4000-8000-000000993042',ARRAY[993103::bigint])
  OR (SELECT quantity FROM inventory.reservations WHERE order_id=993001 AND stock_id=b)<>3
 THEN RAISE EXCEPTION 'Ambiguous partial lot allocation was accepted'; END IF;
 IF NOT inventory.apply_order_item_removal(993001,'00000000-0000-4000-8000-000000993043',ARRAY[993103::bigint,993104])
 THEN RAISE EXCEPTION 'Full multi-lot removal failed'; END IF;
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES('00000000-0000-4000-8000-000000993043','00000000-0000-4000-8000-000000993053',993001,true,3);
 PERFORM commerce.restore_order_stock(993001);
 IF (SELECT available_qty FROM inventory.stock WHERE id=a)<>5
  OR (SELECT available_qty FROM inventory.stock WHERE id=b)<>1
  OR (SELECT state FROM inventory.reservations WHERE order_id=993001 AND stock_id=b)<>'removed'
  OR (SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=a)<>5
  OR EXISTS(SELECT FROM inventory.movements WHERE order_id=993001 AND stock_id=b AND kind='release')
 THEN RAISE EXCEPTION 'Cancellation restored unavailable stock'; END IF;
 IF NOT inventory.apply_order_item_removal(993002,'00000000-0000-4000-8000-000000993044',ARRAY[993105::bigint])
 THEN RAISE EXCEPTION 'Untracked partial removal failed'; END IF;
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES('00000000-0000-4000-8000-000000993044','00000000-0000-4000-8000-000000993054',993001,true,2);
 PERFORM commerce.finish_order_stock(993002,'consumed');
 IF (SELECT available_qty FROM inventory.stock WHERE id=c)<>2
  OR (SELECT quantity FROM inventory.movements WHERE order_id=993002 AND stock_id=c AND kind='consume')<>3
 THEN RAISE EXCEPTION 'Consumption included removed stock'; END IF;
 BEGIN
  UPDATE inventory.order_item_removal_adjustments SET removed_quantity=1 WHERE proposal_id=p;
  RAISE EXCEPTION 'Adjustment was mutable';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END $$;
ROLLBACK;
