CREATE FUNCTION pg_temp.drain_price_alerts() RETURNS void LANGUAGE plpgsql AS $$
DECLARE event bigint;
BEGIN
 LOOP
  SELECT id INTO event FROM notifications.next_offer_alert_events() id LIMIT 1;
  EXIT WHEN event IS NULL;
  IF NOT notifications.process_offer_alert_event(event) THEN RAISE EXCEPTION 'Event not processed'; END IF;
 END LOOP;
END;
$$;
BEGIN;
SET LOCAL session_replication_role=replica;
DELETE FROM inventory.stock_lot_balances WHERE stock_id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS notifications.flush_offer_alert_signals IMMEDIATE;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902001';
 other_actor uuid:='00000000-0000-4000-8000-000000902003'; result jsonb;
BEGIN
 result:=notifications.offer_price_alert(actor,902002,true,false);
 IF result->>'referencePriceMinor' IS DISTINCT FROM '100' OR result->>'referenceCurrency' IS DISTINCT FROM 'USD'
  OR result->>'referenceUnit' IS DISTINCT FROM 'unit' OR result->>'notified' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Price baseline missing: %',result; END IF;
 IF notifications.offer_price_alert(actor,902002,true,false) IS DISTINCT FROM result
 THEN RAISE EXCEPTION 'Retry changed the baseline'; END IF;
 IF notifications.offer_price_alert(other_actor,902002,NULL,false)->>'subscribed' IS DISTINCT FROM 'false'
  OR notifications.offer_price_alert_list(other_actor)<>'[]'::jsonb
 THEN RAISE EXCEPTION 'Price subscription leaked'; END IF;
 IF notifications.offer_price_alert(actor,902002,NULL,true)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Unread notification marked read'; END IF;
 PERFORM notifications.offer_alert(actor,902002,true,false);
END;
$test$;
-- A lower price that rebounds before processing is never announced.
UPDATE catalog.store_items SET price_minor=80 WHERE id=902002;
UPDATE catalog.store_items SET price_minor=100 WHERE id=902002;
SELECT pg_temp.drain_price_alerts();
DO $test$
BEGIN
 IF notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,NULL,false)->>'notified' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Rebounded price was announced'; END IF;
END;
$test$;
-- Changing the currency or unit invalidates the original comparison, even if restored.
UPDATE catalog.store_items SET price_minor=80,currency='EUR' WHERE id=902002;
UPDATE catalog.store_items SET currency='USD',unit='box' WHERE id=902002;
UPDATE catalog.store_items SET unit='unit' WHERE id=902002;
SELECT pg_temp.drain_price_alerts();
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902001'; result jsonb;
BEGIN
 result:=notifications.offer_price_alert(actor,902002,NULL,false);
 IF result->>'notified' IS DISTINCT FROM 'false' OR result->>'comparisonValid' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Incomparable price was announced: %',result; END IF;
 PERFORM notifications.offer_price_alert(actor,902002,false,false);
END;
$test$;
UPDATE catalog.store_items SET price_minor=100 WHERE id=902002;
SELECT notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,true,false);
-- A price drop during a pause is delivered after ordering resumes without another price write.
UPDATE merchants.store_availability SET accepting_orders=false WHERE store_id=902002;
UPDATE catalog.store_items SET price_minor=80 WHERE id=902002;
SELECT pg_temp.drain_price_alerts();
UPDATE merchants.store_availability SET accepting_orders=true WHERE store_id=902002;
SELECT notifications.reconcile_offer_alert(902002);
SELECT pg_temp.drain_price_alerts();
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902001'; result jsonb;
BEGIN
 result:=notifications.offer_price_alert(actor,902002,NULL,true);
 IF result->>'notified' IS DISTINCT FROM 'true' OR result->>'read' IS DISTINCT FROM 'true'
  OR result->>'notifiedPriceMinor' IS DISTINCT FROM '80' OR result->>'referencePriceMinor' IS DISTINCT FROM '100'
 THEN RAISE EXCEPTION 'Price notification or read failed: %',result; END IF;
 IF notifications.offer_price_alert(actor,902002,true,false) IS DISTINCT FROM result
 THEN RAISE EXCEPTION 'Read or retry changed notification'; END IF;
 IF notifications.offer_alert(actor,902002,NULL,false)->>'notified' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Price alert changed availability alert'; END IF;
 PERFORM notifications.offer_price_alert(actor,902002,false,false);
 IF notifications.offer_alert(actor,902002,NULL,false)->>'subscribed' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Price cancellation removed availability alert'; END IF;
END;
$test$;
UPDATE catalog.store_items SET price_minor=0 WHERE id=902002;
DO $test$
BEGIN
 IF notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,true,false)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Zero price accepted a drop alert'; END IF;
END;
$test$;
UPDATE catalog.store_items SET price_minor=100 WHERE id=902002;
SELECT notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,true,false);
UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006';
UPDATE catalog.store_items SET price_minor=70 WHERE id=902002;
SELECT pg_temp.drain_price_alerts();
DO $test$
BEGIN
 IF notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,NULL,false)->>'notified' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Out-of-stock price drop was announced'; END IF;
END;
$test$;
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
SELECT pg_temp.drain_price_alerts();
DO $test$
BEGIN
 IF notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,NULL,false)->>'notifiedPriceMinor' IS DISTINCT FROM '70'
 THEN RAISE EXCEPTION 'Restocked price drop was not announced'; END IF;
END;
$test$;
-- Preferences suppress delivery while preserving stock transitions and pending subscriptions.
SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,false,false);
UPDATE catalog.store_items SET price_minor=100 WHERE id=902002;
SELECT notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,false,false);
SELECT notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,true,false);
SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,true,false);
SELECT notifications.set_customer_preferences('00000000-0000-4000-8000-000000902001',0,false,true);
DO $test$
BEGIN
 IF notifications.customer_preferences('00000000-0000-4000-8000-000000902003')->>'offerAlertsEnabled' IS DISTINCT FROM 'true'
  OR notifications.set_customer_preferences('00000000-0000-4000-8000-000000902001',0,true,true)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Preference ownership or revision failed'; END IF;
END;
$test$;
UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006';
SELECT pg_temp.drain_price_alerts();
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
UPDATE catalog.store_items SET price_minor=60 WHERE id=902002;
SELECT pg_temp.drain_price_alerts();
SELECT notifications.reconcile_offer_alert(902002);
DO $test$
BEGIN
 IF EXISTS(SELECT FROM notifications.offer_alerts WHERE customer_id=902001 AND notified_at IS NOT NULL)
  OR NOT (SELECT armed FROM notifications.offer_alerts WHERE customer_id=902001 AND item_id=902002 AND kind='availability')
  OR EXISTS(SELECT FROM notifications.pending_offer_price_alerts WHERE customer_id=902001)
 THEN RAISE EXCEPTION 'Disabled preferences lost state or delivered'; END IF;
END;
$test$;
SELECT notifications.set_customer_preferences('00000000-0000-4000-8000-000000902001',1,true,true);
SELECT notifications.reconcile_offer_alert(902002);
SELECT pg_temp.drain_price_alerts();
DO $test$
BEGIN
 IF (SELECT count(*) FROM notifications.offer_alerts WHERE customer_id=902001 AND notified_at IS NOT NULL)<>2
 THEN RAISE EXCEPTION 'Re-enabled preferences did not reconcile both alerts'; END IF;
 PERFORM notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,false,false);
 PERFORM notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,false,false);
END;
$test$;
-- Routine stock changes do not fan out to nonqualifying price subscriptions.
INSERT INTO identity.people(id) SELECT generate_series(930000,930204);
INSERT INTO notifications.offer_alerts(customer_id,item_id,store_id,title,measured,armed,kind,
 reference_price_minor,reference_currency,reference_unit,reference_epoch)
 SELECT id,902002,902002,'Synthetic item',false,false,'price',60,'USD','unit',
  coalesce((SELECT epoch FROM notifications.offer_price_epochs WHERE item_id=902002),0)
 FROM identity.people WHERE id BETWEEN 930000 AND 930204;
UPDATE inventory.stock SET available_qty=9 WHERE id='00000000-0000-4000-8000-000000902006';
DO $test$
BEGIN
 IF EXISTS(SELECT FROM notifications.offer_alert_events WHERE item_id=902002)
 THEN RAISE EXCEPTION 'Nonqualifying price alerts created a fan-out'; END IF;
END;
$test$;
UPDATE catalog.store_items SET price_minor=50 WHERE id=902002;
DO $test$
DECLARE event bigint;
BEGIN
 SELECT id INTO event FROM notifications.next_offer_alert_events() id LIMIT 1;
 IF event IS NULL OR NOT notifications.process_offer_alert_event(event)
 THEN RAISE EXCEPTION 'Price event was not processed'; END IF;
 IF (SELECT count(*) FROM notifications.offer_alerts WHERE customer_id BETWEEN 930000 AND 930204 AND notified_at IS NOT NULL)<>100
 THEN RAISE EXCEPTION 'Price fan-out was not bounded'; END IF;
END;
$test$;
SELECT pg_temp.drain_price_alerts();
DO $test$
BEGIN
 IF (SELECT count(*) FROM notifications.offer_alerts WHERE customer_id BETWEEN 930000 AND 930204 AND notified_price_minor=50)<>205
 THEN RAISE EXCEPTION 'Price fan-out did not finish'; END IF;
END;
$test$;
DELETE FROM notifications.offer_alerts WHERE customer_id BETWEEN 930000 AND 930204;
SELECT notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,true,false);
UPDATE catalog.store_items SET available=false WHERE id=902002;
DO $test$
DECLARE current jsonb; cancelled jsonb; other_result jsonb;
BEGIN
 current:=notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,NULL,false);
 cancelled:=notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',902002,false,false);
 other_result:=notifications.offer_price_alert('00000000-0000-4000-8000-000000902003',902002,true,false);
 IF current->>'withdrawn' IS DISTINCT FROM 'true' OR cancelled->>'subscribed' IS DISTINCT FROM 'false'
  OR other_result<>'404'::jsonb
 THEN RAISE EXCEPTION 'Withdrawn offer lifecycle failed: %, %, %',current,cancelled,other_result; END IF;
END;
$test$;
ROLLBACK;
