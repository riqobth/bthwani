-- All changes and generated episodes are rolled back.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
INSERT INTO merchants.store_branches(store_id,id,name,address,service_area_id,enabled)
 VALUES(902002,'00000000-0000-4000-8000-000000905010','Branch','Address',902002,false);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
 VALUES('00000000-0000-4000-8000-000000905011','00000000-0000-4000-8000-000000902005','unit',2,
 '00000000-0000-4000-8000-000000902006',902002,'00000000-0000-4000-8000-000000905010');
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902002';
 root uuid:='00000000-0000-4000-8000-000000902006'; page jsonb; state jsonb;
BEGIN
 IF has_table_privilege('scope_runtime','inventory.reorder_thresholds','SELECT') OR
  has_table_privilege('scope_runtime','notifications.reorder_alerts','SELECT') OR
  has_function_privilege('scope_runtime','notifications.signal_reorder(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Private reorder state exposed'; END IF;
 page:=inventory.owner_reorder_locations(actor,902002,902002,NULL);
 IF page#>>'{central,stockId}' IS DISTINCT FROM root::text OR page#>>'{central,revision}' IS DISTINCT FROM '0'
  OR jsonb_array_length(page->'branches') IS DISTINCT FROM 1 OR page#>>'{branches,0,enabled}' IS DISTINCT FROM 'false'
  OR inventory.owner_reorder_locations('00000000-0000-4000-8000-000000902001',902002,902002,NULL) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Location scope or initial state failed: %',page; END IF;
 state:=inventory.owner_reorder_threshold(actor,902002,902002,root,0,'unit',5,true);
 IF state#>>'{location,revision}' IS DISTINCT FROM '1' OR state#>>'{location,threshold}' IS DISTINCT FROM '5'
  OR inventory.owner_reorder_threshold(actor,902002,902002,root,0,'unit',6,true) IS DISTINCT FROM '409'::jsonb
  OR inventory.owner_reorder_threshold(actor,902002,902002,root,1,'wrong',6,true) IS DISTINCT FROM '409'::jsonb
  OR inventory.owner_reorder_threshold('00000000-0000-4000-8000-000000902001',902002,902002,root,1,'unit',6,true) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Threshold authorization or revision failed: %',state; END IF;
 -- A transient dip inside one transaction must not produce an episode.
 UPDATE inventory.stock SET available_qty=4 WHERE id=root;
 UPDATE inventory.stock SET available_qty=10 WHERE id=root;
END;
$test$;
SET CONSTRAINTS notifications.flush_reorder_signals IMMEDIATE;
DO $test$ BEGIN
 IF EXISTS(SELECT FROM notifications.reorder_alerts WHERE store_id=902002)
 THEN RAISE EXCEPTION 'Transient balance produced an alert'; END IF;
END $test$;
SET CONSTRAINTS notifications.flush_reorder_signals DEFERRED;
UPDATE inventory.stock SET available_qty=4 WHERE id='00000000-0000-4000-8000-000000902006';
SET CONSTRAINTS notifications.flush_reorder_signals IMMEDIATE;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902002'; page jsonb; event bigint; result jsonb;
BEGIN
 page:=notifications.owner_reorder_alerts(actor,902002,NULL);
 event:=(page#>>'{items,0,id}')::bigint;
 IF jsonb_array_length(page->'items') IS DISTINCT FROM 1 OR page#>>'{items,0,availableQty}' IS DISTINCT FROM '4'
  OR page#>>'{items,0,read}' IS DISTINCT FROM 'false' OR event IS NULL
  OR notifications.owner_reorder_alerts('00000000-0000-4000-8000-000000902001',902002,NULL) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Crossing or notification authorization failed: %',page; END IF;
 result:=notifications.read_reorder_alert(actor,902002,event);
 IF result->>'read' IS DISTINCT FROM 'true' OR notifications.read_reorder_alert(actor,902002,event) IS DISTINCT FROM result
  OR notifications.read_reorder_alert('00000000-0000-4000-8000-000000902001',902002,event) IS DISTINCT FROM '404'::jsonb
  OR (SELECT count(*) FROM notifications.reorder_alert_reads WHERE alert_id=event) IS DISTINCT FROM 1
 THEN RAISE EXCEPTION 'Read acknowledgement failed'; END IF;
END $test$;
SET CONSTRAINTS notifications.flush_reorder_signals DEFERRED;
UPDATE inventory.stock SET available_qty=5 WHERE id='00000000-0000-4000-8000-000000902006';
SET CONSTRAINTS notifications.flush_reorder_signals IMMEDIATE;
DO $test$ BEGIN
 IF notifications.owner_reorder_alerts('00000000-0000-4000-8000-000000902002',902002,NULL)->'items' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Threshold equality did not resolve'; END IF;
END $test$;
SET CONSTRAINTS notifications.flush_reorder_signals DEFERRED;
UPDATE inventory.stock SET available_qty=3 WHERE id='00000000-0000-4000-8000-000000902006';
SET CONSTRAINTS notifications.flush_reorder_signals IMMEDIATE;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902002'; root uuid:='00000000-0000-4000-8000-000000902006';
 old_id bigint; page jsonb; state jsonb;
BEGIN
 SELECT min(id) INTO old_id FROM notifications.reorder_alerts WHERE stock_id=root;
 page:=notifications.owner_reorder_alerts(actor,902002,NULL);
 IF ((page#>>'{items,0,id}')::bigint<=old_id) IS NOT FALSE OR page#>>'{items,0,read}' IS DISTINCT FROM 'false'
  OR notifications.read_reorder_alert(actor,902002,old_id) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'New episode inherited an old acknowledgement: %',page; END IF;
 state:=inventory.owner_reorder_threshold(actor,902002,902002,root,1,'unit',NULL,true);
 IF state#>>'{location,revision}' IS DISTINCT FROM '2' OR state#>'{location,threshold}' IS DISTINCT FROM 'null'::jsonb
  OR notifications.owner_reorder_alerts(actor,902002,NULL)->'items' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Disabling did not resolve: %',state; END IF;
 PERFORM inventory.owner_reorder_threshold(actor,902002,902002,root,2,'unit',6,true);
END $test$;
SET CONSTRAINTS notifications.flush_reorder_signals DEFERRED;
-- Root unit changes require all child stock identities to be absent.
DELETE FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000905011';
UPDATE inventory.stock SET unit='new unit' WHERE id='00000000-0000-4000-8000-000000902006';
UPDATE catalog.store_items SET unit='new unit' WHERE id=902002;
UPDATE inventory.stock SET unit='unit' WHERE id='00000000-0000-4000-8000-000000902006';
UPDATE catalog.store_items SET unit='unit' WHERE id=902002;
SET CONSTRAINTS notifications.flush_reorder_signals IMMEDIATE;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902002'; root uuid:='00000000-0000-4000-8000-000000902006'; state jsonb;
BEGIN
 state:=inventory.owner_reorder_threshold(actor,902002,902002,root,NULL,NULL,NULL,false);
 IF state#>>'{location,revision}' IS DISTINCT FROM '5' OR state#>'{location,threshold}' IS DISTINCT FROM 'null'::jsonb
  OR inventory.owner_reorder_threshold(actor,902002,902002,root,3,'unit',6,true) IS DISTINCT FROM '409'::jsonb
  OR notifications.owner_reorder_alerts(actor,902002,NULL)->'items' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Unit ABA did not invalidate the setting: %',state; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=902002 AND store_id=902002;
 IF inventory.owner_reorder_locations(actor,902002,902002,NULL) IS DISTINCT FROM '404'::jsonb
  OR notifications.owner_reorder_alerts(actor,902002,NULL) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Revoked access remained usable'; END IF;
END $test$;
ROLLBACK;
