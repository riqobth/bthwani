-- Uses the published Store and Customers from checkout_saleable_verify.sql.
CREATE FUNCTION pg_temp.drain_offer_alerts() RETURNS void LANGUAGE plpgsql AS $$
DECLARE event bigint;
BEGIN
 LOOP
  SELECT id INTO event FROM notifications.next_offer_alert_events() id LIMIT 1;
  EXIT WHEN event IS NULL;
  IF NOT notifications.process_offer_alert_event(event) THEN RAISE EXCEPTION 'Event was not processed'; END IF;
 END LOOP;
END;
$$;
BEGIN;
SET LOCAL session_replication_role=replica;
DELETE FROM inventory.stock_lot_balances WHERE stock_id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 actor uuid:='00000000-0000-4000-8000-000000902001';
 other_actor uuid:='00000000-0000-4000-8000-000000902003';
 result jsonb;
BEGIN
 result:=notifications.offer_alert(actor,902002,true,false);
 IF result->>'subscribed' IS DISTINCT FROM 'true' OR result->>'notified' IS DISTINCT FROM 'false'
  OR (SELECT count(*) FROM jsonb_object_keys(result))<>8 THEN RAISE EXCEPTION 'Available subscription failed: %',result; END IF;
 IF notifications.offer_alert(actor,902002,true,false) IS DISTINCT FROM result THEN RAISE EXCEPTION 'Retry changed subscription'; END IF;
 IF notifications.offer_alert(other_actor,902002,NULL,false)->>'subscribed' IS DISTINCT FROM 'false'
  OR notifications.offer_alert_list(other_actor)<>'[]'::jsonb THEN RAISE EXCEPTION 'Subscription leaked'; END IF;
 IF notifications.offer_alert(actor,902002,NULL,true)<>'409'::jsonb THEN RAISE EXCEPTION 'Unreadable event marked read'; END IF;
END;
$test$;
-- Platform schedules apply to the available handover methods.
SET LOCAL session_replication_role=replica;
INSERT INTO geography.city_operating_hours(city_id,schedule_enabled) VALUES (902002,true);
UPDATE merchants.store_availability SET platform_city_id=902002,outside_platform_hours_policy='all_orders'
 WHERE store_id=902002;
SET LOCAL session_replication_role=origin;
DO $test$
BEGIN
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Closed platform city accepted an order'; END IF;
 UPDATE merchants.store_availability SET outside_platform_hours_policy='delivery_only' WHERE store_id=902002;
 IF NOT catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Pickup was blocked outside delivery hours'; END IF;
 UPDATE merchants.store_availability SET pickup_enabled=false,delivery_enabled=true WHERE store_id=902002;
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Closed platform delivery was accepted'; END IF;
 UPDATE merchants.store_availability SET pickup_enabled=true,delivery_enabled=false,platform_city_id=NULL WHERE store_id=902002;
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Missing platform city was accepted'; END IF;
END;
$test$;
DELETE FROM geography.city_operating_hours WHERE city_id=902002;
-- Publication and pause changes do not constitute a physical stock loss.
SET CONSTRAINTS notifications.flush_offer_alert_signals IMMEDIATE;
UPDATE merchants.store_availability SET accepting_orders=false WHERE store_id=902002;
SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902003',902002,true,false);
UPDATE merchants.store_availability SET accepting_orders=true WHERE store_id=902002;
SELECT notifications.reconcile_offer_alert(902002);
SELECT pg_temp.drain_offer_alerts();
DO $test$
BEGIN
 IF EXISTS(SELECT FROM notifications.offer_alerts WHERE item_id=902002 AND (armed OR notified_at IS NOT NULL))
 THEN RAISE EXCEPTION 'A pause was treated as stock loss'; END IF;
 PERFORM notifications.offer_alert('00000000-0000-4000-8000-000000902003',902002,false,false);
END;
$test$;
UPDATE catalog.store_items SET available=false WHERE id=902002;
SELECT pg_temp.drain_offer_alerts();
UPDATE catalog.store_items SET available=true WHERE id=902002;
UPDATE merchants.store_availability SET pickup_enabled=false,delivery_enabled=true WHERE store_id=902002;
SELECT notifications.reconcile_offer_alert(902002);
SELECT pg_temp.drain_offer_alerts();
UPDATE merchants.store_availability SET pickup_enabled=true,delivery_enabled=false WHERE store_id=902002;
SELECT notifications.reconcile_offer_alert(902002);
SELECT pg_temp.drain_offer_alerts();
DO $test$
BEGIN
 IF EXISTS(SELECT FROM notifications.offer_alerts WHERE customer_id=902001 AND (armed OR notified_at IS NOT NULL))
 THEN RAISE EXCEPTION 'Publication or handover change was treated as stock loss'; END IF;
END;
$test$;
-- Delivery needs a positive price, central stock and an active service area.
DO $test$
BEGIN
 UPDATE merchants.store_availability SET pickup_enabled=false,delivery_enabled=true WHERE store_id=902002;
 IF NOT catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Valid delivery was blocked'; END IF;
 DELETE FROM merchants.store_service_areas WHERE store_id=902002;
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Delivery without a service area was accepted'; END IF;
 INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (902002,902002);
 UPDATE geography.service_areas SET active=false WHERE id=902002;
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Delivery to an inactive area was accepted'; END IF;
 UPDATE geography.service_areas SET active=true WHERE id=902002;
 UPDATE catalog.store_items SET price_minor=0 WHERE id=902002;
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Zero-price delivery was accepted'; END IF;
 UPDATE merchants.store_availability SET pickup_enabled=true,delivery_enabled=false WHERE store_id=902002;
 IF NOT catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Zero-price pickup was blocked'; END IF;
 UPDATE catalog.store_items SET price_minor=100 WHERE id=902002;
END;
$test$;
-- Scheduled agreement gaps block checkout. Cash requires platform delivery.
SET LOCAL session_replication_role=replica;
INSERT INTO finance.store_agreement_versions
 (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES ('00000000-0000-4000-8000-000000931001',902002,'USD',500,'order_total','platform','cash','truncate_minor',
  tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 VALUES ('00000000-0000-4000-8000-000000931001',902002,'USD',
  tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),902002,gen_random_uuid());
DO $test$
BEGIN
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Cash pickup was accepted'; END IF;
 UPDATE merchants.store_availability SET pickup_enabled=false,delivery_enabled=true,
  store_delivery_enabled=true,platform_delivery_enabled=false WHERE store_id=902002;
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Cash store delivery was accepted'; END IF;
 UPDATE merchants.store_availability SET platform_delivery_enabled=true WHERE store_id=902002;
 IF NOT catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Cash platform delivery was blocked'; END IF;
 UPDATE finance.store_agreement_versions SET payment_mode='mixed' WHERE id='00000000-0000-4000-8000-000000931001';
 UPDATE catalog.store_items SET price_minor=1 WHERE id=902002;
 UPDATE inventory.stock SET available_qty=1 WHERE id='00000000-0000-4000-8000-000000902006';
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'An indivisible mixed payment was accepted'; END IF;
 UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
 IF NOT catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'A valid mixed payment was blocked'; END IF;
 UPDATE catalog.store_items SET price_minor=100 WHERE id=902002;
 UPDATE finance.agreement_activations SET effective=tstzrange(now()+interval '1 hour',now()+interval '2 hours','[)')
  WHERE store_id=902002 AND currency='USD';
 IF catalog.offer_orderable(902002) THEN RAISE EXCEPTION 'Agreement gap accepted an order'; END IF;
 UPDATE merchants.store_availability SET pickup_enabled=true,delivery_enabled=false WHERE store_id=902002;
END;
$test$;
DELETE FROM finance.agreement_activations WHERE store_id=902002 AND currency='USD';
DELETE FROM finance.store_agreement_versions WHERE id='00000000-0000-4000-8000-000000931001';
SET LOCAL session_replication_role=origin;
SELECT pg_temp.drain_offer_alerts();
-- A depletion and refill in the same transaction never became publicly visible.
UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
SET CONSTRAINTS notifications.flush_offer_alert_signals IMMEDIATE;
SELECT pg_temp.drain_offer_alerts();
DO $test$
BEGIN
 IF notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,NULL,false)->>'notified' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Uncommitted stock changes notified'; END IF;
END;
$test$;
UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006';
SELECT pg_temp.drain_offer_alerts();
DO $test$
DECLARE result jsonb;
BEGIN
 result:=notifications.offer_alert('00000000-0000-4000-8000-000000902003',902002,true,false);
 IF result->>'subscribed' IS DISTINCT FROM 'true' OR result->>'notified' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Unavailable subscription failed: %',result; END IF;
END;
$test$;
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
SELECT pg_temp.drain_offer_alerts();
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902001'; other_actor uuid:='00000000-0000-4000-8000-000000902003'; result jsonb;
BEGIN
 result:=notifications.offer_alert(actor,902002,NULL,false);
 IF result->>'notified' IS DISTINCT FROM 'true' OR result->>'read' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Restock did not notify: %',result; END IF;
 IF notifications.offer_alert(other_actor,902002,NULL,false)->>'notified' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Unavailable subscriber was not notified'; END IF;
 result:=notifications.offer_alert(actor,902002,NULL,true);
 IF result->>'read' IS DISTINCT FROM 'true' OR notifications.offer_alert(actor,902002,true,false) IS DISTINCT FROM result
 THEN RAISE EXCEPTION 'Read or retry changed event: %',result; END IF;
 IF notifications.offer_alert(other_actor,902002,NULL,false)->>'read' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Read state leaked'; END IF;
 IF notifications.offer_alert(actor,902002,false,false)->>'subscribed' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Cancellation failed'; END IF;
END;
$test$;
UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
SELECT pg_temp.drain_offer_alerts();
-- A restock while ordering is paused stays armed until the Store accepts orders.
SELECT notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,true,false);
UPDATE inventory.stock SET available_qty=0 WHERE id='00000000-0000-4000-8000-000000902006';
SELECT pg_temp.drain_offer_alerts();
UPDATE merchants.store_availability SET accepting_orders=false WHERE store_id=902002;
UPDATE inventory.stock SET available_qty=10 WHERE id='00000000-0000-4000-8000-000000902006';
SELECT pg_temp.drain_offer_alerts();
DO $test$
BEGIN
 IF notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,NULL,false)->>'notified' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Paused Store sent an alert'; END IF;
END;
$test$;
UPDATE merchants.store_availability SET accepting_orders=true WHERE store_id=902002;
SELECT notifications.reconcile_offer_alert(902002);
SELECT pg_temp.drain_offer_alerts();
DO $test$
BEGIN
 IF notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,NULL,false)->>'notified' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Resumed Store did not send the armed alert'; END IF;
 PERFORM notifications.offer_alert('00000000-0000-4000-8000-000000902001',902002,false,false);
END;
$test$;
-- A popular offer is processed in pages of at most 100 subscribers.
INSERT INTO identity.people(id) SELECT generate_series(920000,920204);
INSERT INTO notifications.offer_alerts(customer_id,item_id,store_id,title,measured,armed)
 SELECT id,902002,902002,'Synthetic item',false,true FROM identity.people WHERE id BETWEEN 920000 AND 920204;
SELECT notifications.record_offer_alert(902002);
DO $test$
DECLARE event bigint;
BEGIN
 SELECT id INTO event FROM notifications.next_offer_alert_events() id LIMIT 1;
 PERFORM notifications.defer_offer_alert_event(event);
 IF EXISTS(SELECT FROM notifications.next_offer_alert_events() id WHERE id=event)
  OR (SELECT attempts FROM notifications.offer_alert_events WHERE id=event)<>1
 THEN RAISE EXCEPTION 'Failed event was not deferred'; END IF;
 UPDATE notifications.offer_alert_events SET retry_at=clock_timestamp() WHERE id=event;
END;
$test$;
DO $test$
DECLARE event bigint;
BEGIN
 SELECT id INTO event FROM notifications.next_offer_alert_events() id LIMIT 1;
 IF event IS NULL OR NOT notifications.process_offer_alert_event(event) THEN RAISE EXCEPTION 'No event processed'; END IF;
 IF (SELECT count(*) FROM notifications.offer_alerts WHERE customer_id BETWEEN 920000 AND 920204 AND notified_at IS NOT NULL)<>100
 THEN RAISE EXCEPTION 'Fan-out exceeded or failed the page size'; END IF;
END;
$test$;
SELECT pg_temp.drain_offer_alerts();
DO $test$
BEGIN
 IF (SELECT count(*) FROM notifications.offer_alerts WHERE customer_id BETWEEN 920000 AND 920204 AND notified_at IS NOT NULL)<>205
 THEN RAISE EXCEPTION 'Fan-out did not finish'; END IF;
END;
$test$;
UPDATE catalog.products SET title='Renamed synthetic item' WHERE id=902003;
DO $test$
BEGIN
 IF notifications.offer_alert('00000000-0000-4000-8000-000000902003',902002,NULL,false)->>'title' IS DISTINCT FROM (SELECT title FROM catalog.variant_details WHERE id=902004)
 THEN RAISE EXCEPTION 'Alert did not use current catalogue title'; END IF;
END;
$test$;
UPDATE catalog.store_items SET available=false WHERE id=902002;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902001'; other_actor uuid:='00000000-0000-4000-8000-000000902003';
BEGIN
 IF notifications.offer_alert_list(actor)<>'[]'::jsonb THEN RAISE EXCEPTION 'Cancelled alert returned'; END IF;
 IF notifications.offer_alert(actor,902002,true,false)<>'404'::jsonb THEN RAISE EXCEPTION 'Withdrawn offer accepted'; END IF;
 IF notifications.offer_alert(other_actor,902002,NULL,false)->>'withdrawn' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Withdrawal was not reported'; END IF;
 IF notifications.offer_alert(other_actor,902002,false,false)->>'subscribed' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Withdrawn subscription could not be cancelled'; END IF;
 IF notifications.offer_alert('00000000-0000-4000-8000-000000999999',902002,true,false)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unlinked subject accepted'; END IF;
END;
$test$;
ROLLBACK;
