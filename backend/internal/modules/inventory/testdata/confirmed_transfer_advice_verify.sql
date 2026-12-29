-- All changes are rolled back in the isolated database.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
INSERT INTO merchants.store_branches(store_id,id,name,address,service_area_id,enabled)
 VALUES(902002,'00000000-0000-4000-8000-000000994110','Advice branch','Address',902002,true);
DELETE FROM inventory.stock_lot_balances WHERE stock_id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock SET available_qty=20 WHERE id='00000000-0000-4000-8000-000000902006';
INSERT INTO inventory.stock_lots(id,root_stock_id,code,unit,expires_on) VALUES
 ('00000000-0000-4000-8000-000000994111','00000000-0000-4000-8000-000000902006','advice-unsafe','unit',CURRENT_DATE+1),
 ('00000000-0000-4000-8000-000000994112','00000000-0000-4000-8000-000000902006','advice-safe','unit',CURRENT_DATE+2);
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity) VALUES
 ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000994111',4),
 ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000994112',6);
UPDATE inventory.movements SET recorded_at=statement_timestamp()-interval '10 days'
 WHERE stock_id='00000000-0000-4000-8000-000000902006' AND kind='opening';
INSERT INTO inventory.movements(stock_id,kind,origin,unit,available_after,recorded_at)
 SELECT id,'opening','native',unit,20,statement_timestamp()-interval '10 days'
 FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006'
 AND NOT EXISTS(SELECT FROM inventory.movements WHERE stock_id=inventory.stock.id AND kind='opening');
INSERT INTO inventory.movements(stock_id,order_id,kind,origin,previous_unit,unit,
 available_before,available_after,quantity,recorded_at)
 SELECT id,994117,'consume','native',unit,unit,20,20,10,statement_timestamp()-interval '1 day'
 FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006';
SET LOCAL session_replication_role=origin;
DO $$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902002';
 root uuid:='00000000-0000-4000-8000-000000902006';
 branch uuid:='00000000-0000-4000-8000-000000994110';
 shipment uuid:='00000000-0000-4000-8000-000000994113';
 safe uuid:='00000000-0000-4000-8000-000000994112';
 evidence jsonb; result jsonb;
BEGIN
 result:=inventory.record_stock_shipment_lot(actor,902002,902002,shipment,NULL,root,branch,'dispatch',10,'ADVICE-TEST',NULL,false);
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Dispatch failed: %',result; END IF;
 result:=inventory.stop_unsafe_lot(actor,902002,902002,'00000000-0000-4000-8000-000000994114',
  '00000000-0000-4000-8000-000000994111','Unsafe');
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Stop failed: %',result; END IF;
 evidence:=inventory.replenishment_evidence(actor,902002,902002);
 IF evidence->>'available'<>'10' OR evidence->>'confirmedTransfers'<>'6'
  OR (evidence->>'historyDays')::integer NOT BETWEEN 9 AND 10 OR evidence->>'consumed'<>'10'
 THEN RAISE EXCEPTION 'Unsafe transit included: %',evidence; END IF;
 result:=inventory.record_stock_shipment_lot(actor,902002,902002,'00000000-0000-4000-8000-000000994115',
  shipment,NULL,NULL,'receive',2,'Received',safe,false);
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Receive failed: %',result; END IF;
 result:=inventory.record_stock_shipment_lot(actor,902002,902002,'00000000-0000-4000-8000-000000994116',
  shipment,NULL,NULL,'loss',1,'Lost',safe,false);
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Loss failed: %',result; END IF;
 evidence:=inventory.replenishment_evidence(actor,902002,902002);
 IF evidence->>'available'<>'12' OR evidence->>'confirmedTransfers'<>'3'
 THEN RAISE EXCEPTION 'Partial receipt or loss counted twice: %',evidence; END IF;
 UPDATE merchants.store_branches SET enabled=false WHERE store_id=902002 AND id=branch;
 evidence:=inventory.replenishment_evidence(actor,902002,902002);
 IF evidence->>'available'<>'10' OR evidence->>'confirmedTransfers'<>'0'
 THEN RAISE EXCEPTION 'Disabled destination counted: %',evidence; END IF;
 IF inventory.replenishment_evidence('00000000-0000-4000-8000-000000902001',902002,902002)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unauthorized advice'; END IF;
END $$;
ROLLBACK;
