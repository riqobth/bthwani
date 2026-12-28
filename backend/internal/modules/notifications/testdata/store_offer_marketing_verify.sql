-- The checkout fixture supplies a published Store and two isolated Customers.
BEGIN;
SET CONSTRAINTS catalog.flush_offer_publications IMMEDIATE;
CREATE FUNCTION pg_temp.add_marketing_offer(n bigint,direct boolean DEFAULT false,quantity integer DEFAULT 10) RETURNS void LANGUAGE plpgsql AS $$
DECLARE sku uuid:=('00000000-0000-4000-8000-'||lpad((n+1000)::text,12,'0'))::uuid;
 stock uuid:=('00000000-0000-4000-8000-'||lpad((n+2000)::text,12,'0'))::uuid;
 request_key uuid:=('00000000-0000-4000-8000-'||lpad((n+3000)::text,12,'0'))::uuid;
BEGIN
 -- Create a hidden offer without publishing it, then expose it through the real trigger.
 SET LOCAL session_replication_role=replica;
 INSERT INTO catalog.variants(id,product_id,label) OVERRIDING SYSTEM VALUE
  VALUES(n,902003,'Synthetic marketing '||n::text);
 INSERT INTO catalog.store_skus(id,variant_id,store_id) VALUES(sku,n,902002);
 INSERT INTO inventory.stock(id,sku_id,unit,available_qty) VALUES(stock,sku,'unit',quantity);
 IF NOT direct THEN
  INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id,available)
   VALUES(n,902002,request_key,'unit',100,'USD',sku,stock,false);
 END IF;
 SET LOCAL session_replication_role=origin;
 IF direct THEN
  INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id,available)
   VALUES(n,902002,request_key,'unit',100,'USD',sku,stock,true);
 ELSE
  UPDATE catalog.store_items SET available=true WHERE id=n;
 END IF;
END;
$$;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000902001';
 other_actor uuid:='00000000-0000-4000-8000-000000902003'; result jsonb;
BEGIN
 result:=notifications.store_offer_follow(actor,902002,true);
 IF result->>'following' IS DISTINCT FROM 'true' OR result->>'marketingEnabled' IS DISTINCT FROM 'true'
  OR notifications.store_offer_follow(actor,902002,true) IS DISTINCT FROM result
  OR notifications.store_offer_follow(other_actor,902002,NULL)->>'following' IS DISTINCT FROM 'false'
  OR notifications.followed_offer_stores(other_actor)<>'[]'::jsonb
 THEN RAISE EXCEPTION 'Store consent or isolation failed: %',result; END IF;
 IF notifications.store_offer_follow(actor,999999999,true)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unknown Store was followed'; END IF;
END;
$test$;
SELECT pg_temp.add_marketing_offer(940001);
SELECT pg_temp.add_marketing_offer(940002);
SELECT pg_temp.add_marketing_offer(940003,true);
-- Supply a deterministic daytime clock to the private delivery helper.
UPDATE catalog.offer_publications SET first_public_at='2026-01-02 11:00+03' WHERE item_id BETWEEN 940001 AND 940003;
UPDATE notifications.store_offer_follows SET consented_at='2026-01-01 09:00+03' WHERE customer_id=902001;
DO $test$
DECLARE event bigint; result jsonb;
BEGIN
 IF (SELECT count(*) FROM notifications.store_offer_events WHERE item_id BETWEEN 940001 AND 940003)<>3
 THEN RAISE EXCEPTION 'First publication did not enqueue'; END IF;
 FOR event IN 940001..940003 LOOP
  IF NOT notifications.fanout_store_offer(event) OR notifications.fanout_store_offer(event)
  THEN RAISE EXCEPTION 'Event retry was not idempotent: %',event; END IF;
 END LOOP;
 IF (SELECT count(*) FROM notifications.store_offer_messages WHERE customer_id=902001)<>3
  OR EXISTS(SELECT FROM notifications.store_offer_messages WHERE customer_id=902003)
 THEN RAISE EXCEPTION 'Recipient fan-out leaked or missed consent'; END IF;
 IF NOT notifications.deliver_store_offer(902001,940001,'2026-01-02 12:00+03')
  OR notifications.deliver_store_offer(902001,940001,'2026-01-02 12:01+03')
 THEN RAISE EXCEPTION 'Delivery was not idempotent'; END IF;
 result:=notifications.read_store_offer_message('00000000-0000-4000-8000-000000902001',940001);
 IF result->>'read' IS DISTINCT FROM 'true' OR result->>'title' IS NULL
  OR notifications.read_store_offer_message('00000000-0000-4000-8000-000000902003',940001)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Private inbox read failed: %',result; END IF;
 PERFORM notifications.deliver_store_offer(902001,940002,'2026-01-02 12:01+03');
 IF (SELECT delivered_at IS NOT NULL FROM notifications.store_offer_messages WHERE customer_id=902001 AND item_id=940002)
  OR (SELECT not_before FROM notifications.store_offer_messages WHERE customer_id=902001 AND item_id=940002)
    <>'2026-01-03 12:00+03'::timestamptz
 THEN RAISE EXCEPTION 'Daily frequency was not enforced'; END IF;
 IF notifications.next_marketing_time('2026-01-02 22:00+03',NULL)<>'2026-01-03 08:00+03'::timestamptz
  OR notifications.next_marketing_time('2026-01-02 07:59+03',NULL)<>'2026-01-02 08:00+03'::timestamptz
  OR notifications.next_marketing_time('2026-01-02 08:00+03',NULL)<>'2026-01-02 08:00+03'::timestamptz
 THEN RAISE EXCEPTION 'Asia/Aden quiet hours failed'; END IF;
END;
$test$;
-- Withdrawal cannot create another first publication or expose new private titles.
UPDATE catalog.store_items SET available=false WHERE id=940001;
UPDATE catalog.store_items SET available=true WHERE id=940001;
UPDATE catalog.store_items SET available=false WHERE id=940001;
DO $test$
DECLARE result jsonb;
BEGIN
 result:=notifications.store_offer_inbox('00000000-0000-4000-8000-000000902001',NULL)->'items'->0;
 IF result->>'withdrawn' IS DISTINCT FROM 'true' OR result->>'title' IS NULL
  OR EXISTS(SELECT FROM notifications.store_offer_events WHERE item_id=940001)
 THEN RAISE EXCEPTION 'Withdrawal history or deduplication failed: %',result; END IF;
 IF notifications.store_offer_inbox('00000000-0000-4000-8000-000000902003',NULL)->'items'<>'[]'::jsonb
 THEN RAISE EXCEPTION 'Inbox leaked to another Customer'; END IF;
 PERFORM notifications.store_offer_follow('00000000-0000-4000-8000-000000902001',902002,false);
 PERFORM notifications.deliver_store_offer(902001,940003,'2026-01-03 12:00+03');
 IF EXISTS(SELECT FROM notifications.store_offer_messages WHERE customer_id=902001 AND item_id=940003)
 THEN RAISE EXCEPTION 'Unfollow did not cancel pending delivery'; END IF;
 PERFORM notifications.store_offer_follow('00000000-0000-4000-8000-000000902001',902002,true);
END;
$test$;
SELECT pg_temp.add_marketing_offer(940004);
UPDATE catalog.offer_publications SET first_public_at='2026-01-02 11:00+03' WHERE item_id=940004;
SELECT notifications.fanout_store_offer(940004);
DO $test$
BEGIN
 IF EXISTS(SELECT FROM notifications.store_offer_messages WHERE customer_id=902001 AND item_id=940004)
 THEN RAISE EXCEPTION 'Refollow authorized an earlier publication'; END IF;
END;
$test$;
-- Preference re-enabling cannot authorize events from before the new boundary.
SELECT notifications.set_customer_preferences('00000000-0000-4000-8000-000000902001',0,true,false);
SELECT notifications.set_customer_preferences('00000000-0000-4000-8000-000000902001',1,true,true);
DO $test$
BEGIN
 PERFORM notifications.deliver_store_offer(902001,940002,'2026-01-03 12:00+03');
 IF EXISTS(SELECT FROM notifications.store_offer_messages WHERE customer_id=902001 AND item_id=940002)
  OR notifications.customer_preferences('00000000-0000-4000-8000-000000902003')->>'storeMarketingEnabled' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Marketing preference boundary or ownership failed'; END IF;
END;
$test$;
-- A large audience is expanded in bounded, restartable pages.
INSERT INTO identity.people(id) SELECT generate_series(950000,950204);
INSERT INTO notifications.store_offer_follows(customer_id,store_id,store_name,consented_at)
 SELECT id,902002,'Synthetic expiry store','2026-01-01 09:00+03' FROM identity.people WHERE id BETWEEN 950000 AND 950204;
SELECT pg_temp.add_marketing_offer(940005);
UPDATE catalog.offer_publications SET first_public_at='2026-01-02 11:00+03' WHERE item_id=940005;
DO $test$
BEGIN
 IF NOT notifications.fanout_store_offer(940005) THEN RAISE EXCEPTION 'First fan-out failed'; END IF;
 IF (SELECT count(*) FROM notifications.store_offer_messages WHERE item_id=940005)<>100
 THEN RAISE EXCEPTION 'First fan-out page was not bounded'; END IF;
 IF NOT notifications.fanout_store_offer(940005) THEN RAISE EXCEPTION 'Second fan-out failed'; END IF;
 IF NOT notifications.fanout_store_offer(940005) THEN RAISE EXCEPTION 'Third fan-out failed'; END IF;
 IF notifications.fanout_store_offer(940005) THEN RAISE EXCEPTION 'Completed fan-out repeated'; END IF;
 IF (SELECT count(*) FROM notifications.store_offer_messages WHERE item_id=940005)<>205
 THEN RAISE EXCEPTION 'Fan-out restart or deduplication failed'; END IF;
 IF (SELECT count(*) FROM notifications.store_marketing_consent_events WHERE customer_id=902001)<>5
 THEN RAISE EXCEPTION 'Consent changes were not recorded exactly once'; END IF;
END;
$test$;
-- A suspended Store remains visible in consent management and can be stopped.
UPDATE merchants.merchants SET state='pending' WHERE id=902002;
SELECT pg_temp.add_marketing_offer(940006);
DO $test$
BEGIN
 IF EXISTS(SELECT FROM catalog.offer_publications WHERE item_id=940006)
 THEN RAISE EXCEPTION 'A suspended Store exposed an offer'; END IF;
END;
$test$;
DO $test$
DECLARE result jsonb;
BEGIN
 result:=notifications.followed_offer_stores('00000000-0000-4000-8000-000000902001')->0;
 IF result->>'published' IS DISTINCT FROM 'false' OR
  notifications.store_offer_follow('00000000-0000-4000-8000-000000902001',902002,false)->>'following' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Suspended Store consent could not be revoked: %',result; END IF;
END;
$test$;
UPDATE merchants.merchants SET state='active' WHERE id=902002;
DO $test$
BEGIN
 IF NOT EXISTS(SELECT FROM notifications.store_offer_events WHERE item_id=940006)
  OR EXISTS(SELECT FROM notifications.store_offer_events WHERE item_id=940001)
 THEN RAISE EXCEPTION 'Merchant reactivation missed or repeated a publication'; END IF;
END;
$test$;
-- A visible listing starts at the first public, saleable stock. Restocking
-- after an earlier publication cannot send another new-offer notification.
SELECT pg_temp.add_marketing_offer(940007,false,0);
DO $test$
BEGIN
 IF EXISTS(SELECT FROM catalog.offer_publications WHERE item_id=940007)
 THEN RAISE EXCEPTION 'An out-of-stock offer was recorded as public'; END IF;
END;
$test$;
UPDATE inventory.stock SET available_qty=10 WHERE id=(SELECT stock_id FROM catalog.store_items WHERE id=940007);
DO $test$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.offer_publications WHERE item_id=940007 AND first_public_at IS NOT NULL)
 THEN RAISE EXCEPTION 'First saleable stock did not publish the offer'; END IF;
END;
$test$;
DELETE FROM notifications.store_offer_events WHERE item_id=940007;
UPDATE inventory.stock SET available_qty=0 WHERE id=(SELECT stock_id FROM catalog.store_items WHERE id=940007);
UPDATE inventory.stock SET available_qty=10 WHERE id=(SELECT stock_id FROM catalog.store_items WHERE id=940007);
DO $test$
BEGIN
 IF EXISTS(SELECT FROM notifications.store_offer_events WHERE item_id=940007)
 THEN RAISE EXCEPTION 'Restocking repeated a new-offer notification'; END IF;
END;
$test$;
UPDATE inventory.stock SET available_qty=0 WHERE id=(SELECT stock_id FROM catalog.store_items WHERE id=940002);
DO $test$
DECLARE result jsonb;
BEGIN
 result:=notifications.store_offer_inbox('00000000-0000-4000-8000-000000902001',NULL)->'items'->0;
 -- The delivered offer 940001 was withdrawn above. Exercise stock loss on a
 -- delivered message independently of the other delivery scenarios.
 UPDATE notifications.store_offer_messages SET delivered_at='2026-01-03 12:00+03',
  not_before='2026-01-03 12:00+03',title='Synthetic',store_name='Synthetic',measured=false
  WHERE customer_id=902001 AND item_id=940002;
 IF notifications.store_offer_inbox('00000000-0000-4000-8000-000000902001',NULL)->'items'->0->>'withdrawn' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Stock loss did not end the inbox offer'; END IF;
END;
$test$;
-- Inbox order follows delivery time, using item ID as a tie-breaker.
INSERT INTO notifications.store_offer_messages(customer_id,item_id,store_id,store_name,title,measured,not_before,expires_at,delivered_at)
 SELECT 950000,970000+g,902002,'Synthetic','Synthetic',false,
  '2026-01-02 12:00+03','2026-01-04 12:00+03','2026-01-02 12:00+03'::timestamptz+(100-g)*interval '1 minute'
 FROM generate_series(1,52) g;
DO $test$
DECLARE first_page jsonb; next_page jsonb;
BEGIN
 SELECT notifications.store_offer_inbox('00000000-0000-4000-8000-000000902003',970001) INTO next_page;
 IF next_page<>'400'::jsonb THEN RAISE EXCEPTION 'Foreign inbox cursor was accepted'; END IF;
 IF (SELECT item_id FROM notifications.store_offer_messages WHERE customer_id=950000 AND delivered_at IS NOT NULL
  ORDER BY delivered_at DESC,item_id DESC LIMIT 1)<>970001
 THEN RAISE EXCEPTION 'Inbox fixture order failed'; END IF;
END;
$test$;
-- Attach a subject to the synthetic pagination Customer.
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000950000',950000);
DO $test$
DECLARE first_page jsonb; next_page jsonb;
BEGIN
 first_page:=notifications.store_offer_inbox('00000000-0000-4000-8000-000000950000',NULL);
 next_page:=notifications.store_offer_inbox('00000000-0000-4000-8000-000000950000',970050);
 IF first_page->'items'->0->>'itemId'<>'970001' OR first_page->>'more'<>'true'
  OR next_page->'items'->0->>'itemId'<>'970051' OR jsonb_array_length(next_page->'items')<>2
 THEN RAISE EXCEPTION 'Delivery-time cursor skipped or repeated messages'; END IF;
END;
$test$;
ROLLBACK;
