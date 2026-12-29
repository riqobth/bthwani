-- Run against the disposable database after the checkout fixture.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DELETE FROM inventory.stock_lot_balances WHERE stock_id='00000000-0000-4000-8000-000000902006';
INSERT INTO inventory.stock_lots(id,root_stock_id,code,unit,expires_on) VALUES
 ('00000000-0000-4000-8000-000000906001','00000000-0000-4000-8000-000000902006','expiry-check-near','unit',timezone('Asia/Aden',statement_timestamp())::date+7),
 ('00000000-0000-4000-8000-000000906002','00000000-0000-4000-8000-000000902006','expiry-check-later','unit',timezone('Asia/Aden',statement_timestamp())::date+8),
 ('00000000-0000-4000-8000-000000906003','00000000-0000-4000-8000-000000902006','expiry-check-expired','unit',timezone('Asia/Aden',statement_timestamp())::date-1),
 ('00000000-0000-4000-8000-000000906004','00000000-0000-4000-8000-000000902006','expiry-check-empty','unit',timezone('Asia/Aden',statement_timestamp())::date);
INSERT INTO inventory.stock_lot_balances(id,stock_id,lot_id,quantity) VALUES
 ('00000000-0000-4000-8000-000000907001','00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000906001',3),
 ('00000000-0000-4000-8000-000000907002','00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000906002',3),
 ('00000000-0000-4000-8000-000000907003','00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000906003',2),
 ('00000000-0000-4000-8000-000000907004','00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000906004',0);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902002';
 outsider uuid:='00000000-0000-4000-8000-000000902001';
 balance uuid:='00000000-0000-4000-8000-000000907001';
 expiry date:=timezone('Asia/Aden',statement_timestamp())::date+7; state jsonb; page jsonb; receipt jsonb;
BEGIN
 IF has_table_privilege('scope_runtime','notifications.lot_expiry_preferences','SELECT')
  OR has_function_privilege('scope_runtime','notifications.lot_expiry_rows(bigint,bigint,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Private expiry state exposed'; END IF;
 state:=notifications.lot_expiry_preference(actor,902002,NULL,NULL,false);
 IF state IS DISTINCT FROM '{"days":null,"revision":"0"}'::jsonb
  OR notifications.owner_lot_expiry_alerts(actor,902002,NULL)->'items' IS DISTINCT FROM '[]'::jsonb
  OR notifications.lot_expiry_preference(outsider,902002,0,7,true) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Expiry default or authorization failed'; END IF;
 state:=notifications.lot_expiry_preference(actor,902002,0,7,true);
 IF state IS DISTINCT FROM '{"days":7,"revision":"1"}'::jsonb
  OR notifications.lot_expiry_preference(actor,902002,0,7,true) IS DISTINCT FROM state
  OR notifications.lot_expiry_preference(actor,902002,0,8,true) IS DISTINCT FROM '409'::jsonb
  OR notifications.lot_expiry_preference(actor,902002,1,91,true) IS DISTINCT FROM '400'::jsonb
 THEN RAISE EXCEPTION 'Expiry revision failed'; END IF;
 page:=notifications.owner_lot_expiry_alerts(actor,902002,NULL);
 IF jsonb_array_length(page->'items') IS DISTINCT FROM 2
  OR page#>>'{items,0,balanceId}' IS DISTINCT FROM balance::text
  OR page#>>'{items,0,read}' IS DISTINCT FROM 'false'
  OR notifications.owner_lot_expiry_alerts(outsider,902002,NULL) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Expiry selection failed: %',page; END IF;
 receipt:=notifications.read_lot_expiry_alert(actor,902002,balance,expiry);
 IF receipt->>'read' IS DISTINCT FROM 'true'
  OR notifications.read_lot_expiry_alert(actor,902002,balance,expiry) IS DISTINCT FROM receipt
  OR notifications.read_lot_expiry_alert(actor,902002,balance,expiry+1) IS DISTINCT FROM '409'::jsonb
  OR notifications.read_lot_expiry_alert(outsider,902002,balance,expiry) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Expiry acknowledgement failed'; END IF;
 UPDATE inventory.stock_lot_balances SET quantity=0 WHERE id=balance;
 IF notifications.read_lot_expiry_alert(actor,902002,balance,expiry) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Empty lot remained actionable'; END IF;
 PERFORM notifications.lot_expiry_preference(actor,902002,1,NULL,true);
 IF notifications.owner_lot_expiry_alerts(actor,902002,NULL)->'items' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Disabled expiry remained visible'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=902002 AND store_id=902002;
 IF notifications.owner_lot_expiry_alerts(actor,902002,NULL) IS DISTINCT FROM '404'::jsonb
  OR notifications.lot_expiry_preference(actor,902002,NULL,NULL,false) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Revoked access remained usable'; END IF;
END $test$;
ROLLBACK;
