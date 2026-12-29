-- Exercise a fully reserved lot and physical release in a disposable database.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DELETE FROM inventory.stock_lot_balances WHERE stock_id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
INSERT INTO inventory.stock_lots(id,root_stock_id,code,unit,expires_on) VALUES
 ('00000000-0000-4000-8000-000000994001','00000000-0000-4000-8000-000000902006','unsafe-test','unit',CURRENT_DATE+1),
 ('00000000-0000-4000-8000-000000994002','00000000-0000-4000-8000-000000902006','safe-test','unit',CURRENT_DATE+2);
INSERT INTO inventory.stock_lots(id,root_stock_id,code,unit,expires_on)
 VALUES('00000000-0000-4000-8000-000000994006','00000000-0000-4000-8000-000000902006','derived-test','unit',CURRENT_DATE+1);
INSERT INTO catalog.bundle_recipes(id,store_id,request_id,name)
 VALUES('00000000-0000-4000-8000-000000994008',902002,'00000000-0000-4000-8000-000000994009','Synthetic trace');
INSERT INTO inventory.bundle_assemblies(request_id,store_id,recipe_id,output_item_id,actor_id,bundles,result)
 VALUES('00000000-0000-4000-8000-000000994007',902002,'00000000-0000-4000-8000-000000994008',902002,902002,1,'{}');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity) VALUES
 ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000994001',4),
 ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000994002',6);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(994001,'00000000-0000-4000-8000-000000994003',902001,902002,'pending','USD',100);
SET LOCAL session_replication_role=origin;
UPDATE inventory.bundle_assemblies SET result=jsonb_build_object('lotTrace',jsonb_build_object(
 'output',jsonb_build_object('lotId','00000000-0000-4000-8000-000000994006'),
 'inputs',jsonb_build_array(jsonb_build_object('lotId','00000000-0000-4000-8000-000000994001'))))
 WHERE request_id='00000000-0000-4000-8000-000000994007';
SELECT inventory.reserve(994001,'00000000-0000-4000-8000-000000902006','unit',4);
DO $$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902002';
 root uuid:='00000000-0000-4000-8000-000000902006';
 lot uuid:='00000000-0000-4000-8000-000000994001';
 req uuid:='00000000-0000-4000-8000-000000994004';
 receipt jsonb; page jsonb;
BEGIN
 IF has_table_privilege('scope_runtime','inventory.unsafe_lot_stops','SELECT')
  OR has_function_privilege('scope_runtime','inventory.guard_unsafe_order_lots(bigint)','EXECUTE')
 THEN RAISE EXCEPTION 'Unsafe lot records exposed'; END IF;
 IF inventory.stop_unsafe_lot('00000000-0000-4000-8000-000000902001',902002,902002,req,lot,'Unsafe')<>'404'::jsonb
  OR inventory.stop_unsafe_lot(actor,902002,902002,req,lot,'')<>'400'::jsonb
 THEN RAISE EXCEPTION 'Unsafe lot authorization or validation failed'; END IF;
 page:=inventory.owner_stock_lot_page(actor,902002,902002,NULL);
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(page) x WHERE x->>'lotId'=lot::text AND x->>'quantity'='0')
 THEN RAISE EXCEPTION 'Fully held lot not selectable: %',page; END IF;
 receipt:=inventory.stop_unsafe_lot(actor,902002,902002,req,lot,'Unsafe');
 IF receipt->>'lotId'<>lot::text OR inventory.stop_unsafe_lot(actor,902002,902002,req,lot,'Unsafe')<>receipt
  OR inventory.stop_unsafe_lot(actor,902002,902002,req,lot,'Changed')<>'409'::jsonb
  OR inventory.stop_unsafe_lot(actor,902002,902002,'00000000-0000-4000-8000-000000994005',lot,'Unsafe')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Unsafe lot replay failed'; END IF;
 IF inventory.saleable_lot_qty(root,6)<>6 OR
  inventory.owner_order_stock_review(actor,902002,994001,NULL)#>>'{lots,0,stopped}'<>'true'
  OR NOT inventory.lot_is_stopped('00000000-0000-4000-8000-000000994006')
 THEN RAISE EXCEPTION 'Held unsafe lot not reviewed'; END IF;
 BEGIN
  PERFORM inventory.guard_unsafe_order_lots(994001);
  RAISE EXCEPTION 'Unsafe held order was allowed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 PERFORM inventory.finish_reservation(994001,root,'released');
 IF inventory.saleable_lot_qty(root,10)<>6 OR (SELECT available_qty FROM inventory.stock WHERE id=root)<>10
 THEN RAISE EXCEPTION 'Unsafe release altered physical or saleable quantity'; END IF;
 BEGIN
  PERFORM inventory.take_stock_lots(root,7,10,false);
  RAISE EXCEPTION 'Unsafe stock allocated for sale';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 IF jsonb_array_length(inventory.take_stock_lots(root,6,10,false))<>1
 THEN RAISE EXCEPTION 'Safe lot allocation failed'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=902002 AND store_id=902002;
 IF inventory.stop_unsafe_lot(actor,902002,902002,req,lot,'Unsafe')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked unsafe lot access remained usable'; END IF;
END $$;
ROLLBACK;
