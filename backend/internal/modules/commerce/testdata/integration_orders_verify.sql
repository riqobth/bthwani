-- Store integration projections and durable event snapshots. Rolled back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (913001),(913002);
INSERT INTO merchants.merchants(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (913002,913002,'active');
INSERT INTO merchants.stores(id,name) OVERRIDING SYSTEM VALUE VALUES (913002,'Integration Store'),(913003,'Other Store');
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,revision,handover_method)
 OVERRIDING SYSTEM VALUE VALUES
 (913101,'00000000-0000-4000-8000-000000913101',913001,913002,'pending','YER',100,1,'pickup'),
 (913102,'00000000-0000-4000-8000-000000913102',913001,913003,'accepted','YER',200,2,'pickup');
INSERT INTO developer.webhook_endpoints(id,owner_scope,destination_url,events,signing_secret_hash,signing_secret_ciphertext,created_by)
 OVERRIDING SYSTEM VALUE VALUES
 (913001,'store:913002','https://example.invalid/hook',ARRAY['order.created','order.status_changed'],repeat('a',64),'synthetic',913002),
 (913002,'store:913003','https://example.invalid/other',ARRAY['order.created','order.status_changed'],repeat('a',64),'synthetic',913002);
SET LOCAL session_replication_role=origin;
-- Exercise the production trigger with a minimal table so unrelated checkout
-- requirements do not obscure event routing and snapshot assertions.
CREATE TEMP TABLE integration_order_event_test(id bigint,store_id bigint,status text,revision bigint);
CREATE TRIGGER integration_order_event_test AFTER INSERT OR UPDATE OF status ON integration_order_event_test
 FOR EACH ROW EXECUTE FUNCTION commerce.publish_integration_order_event();
INSERT INTO integration_order_event_test VALUES (913101,913002,'pending',1);
UPDATE integration_order_event_test SET status='accepted',revision=2 WHERE id=913101;
UPDATE integration_order_event_test SET status='accepted',revision=3 WHERE id=913101;
DO $test$
BEGIN
 IF (SELECT count(*) FROM developer.webhook_deliveries WHERE endpoint_id=913001)<>2
  OR EXISTS(SELECT FROM developer.webhook_deliveries WHERE endpoint_id=913002)
 THEN RAISE EXCEPTION 'Event routing or duplicate suppression failed'; END IF;
 IF NOT EXISTS(SELECT FROM developer.webhook_deliveries WHERE endpoint_id=913001
   AND event_id='order:913101:2:order.status_changed'
   AND payload->'data'->>'status'='accepted' AND payload->'data'->>'revision'='2')
 THEN RAISE EXCEPTION 'Event snapshot was not preserved'; END IF;
 IF commerce.read_integration_store_orders(913002) IS DISTINCT FROM
    '[{"orderId":913101,"storeId":913002,"status":"pending","revision":"1"}]'::jsonb
  OR commerce.read_integration_store_orders(913003) IS DISTINCT FROM
    '[{"orderId":913102,"storeId":913003,"status":"accepted","revision":"2"}]'::jsonb
  OR commerce.read_integration_store_orders(0) IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Unexpected order disclosure'; END IF;
 IF NOT EXISTS(SELECT FROM pg_trigger WHERE tgrelid='commerce.orders'::regclass
  AND tgname='publish_integration_order_event' AND tgenabled='O')
 THEN RAISE EXCEPTION 'Order event trigger missing'; END IF;
END;
$test$;
ROLLBACK;
