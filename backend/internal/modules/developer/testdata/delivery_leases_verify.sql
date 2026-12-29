BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(941001);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES('00000000-0000-4000-8000-000000941001',941001);
INSERT INTO operators.operators(id,person_id,state) VALUES(941001,941001,'active');
INSERT INTO developer.grants(person_id,capability) VALUES(941001,'credentials_manage'),(941001,'webhooks_manage');
INSERT INTO developer.scope_grants(person_id,capability,owner_scope) VALUES
 (941001,'credentials_manage','store:941001'),(941001,'webhooks_manage','store:941001');
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000941001';
 claim uuid:='00000000-0000-4000-8000-000000941002';
 endpoint bigint; delivery bigint; n integer; first_id bigint; replacement jsonb;
BEGIN
 endpoint:=developer.create_webhook_endpoint(actor,'store:941001','https://example.invalid/hook',
  ARRAY['order.created'],repeat('a',64),'encrypted');
 PERFORM developer.enqueue_webhook_delivery('store:941001','event-lease','order.created','{"id":1}'::jsonb);
 SELECT delivery_id INTO STRICT delivery FROM developer.claim_pending_webhook_deliveries(claim,1,30);
 IF NOT developer.webhook_dispatch_allowed(delivery,claim) THEN RAISE EXCEPTION 'Fresh lease denied'; END IF;
 UPDATE developer.webhook_deliveries SET claimed_until=clock_timestamp()-interval '1 second' WHERE id=delivery;
 IF developer.webhook_dispatch_allowed(delivery,claim) THEN RAISE EXCEPTION 'Expired lease allowed'; END IF;
 PERFORM * FROM developer.claim_pending_webhook_deliveries(claim,1,30);
 IF NOT EXISTS(SELECT FROM developer.webhook_deliveries WHERE id=delivery AND status='unknown' AND diagnostic_code='lease_expired')
  OR NOT EXISTS(SELECT FROM developer.webhook_deliveries WHERE endpoint_id=endpoint AND event_id='event-lease' AND attempt=2 AND status='pending')
 THEN RAISE EXCEPTION 'Expired lease did not consume attempt'; END IF;
 UPDATE developer.webhook_deliveries SET next_retry_at=NULL WHERE endpoint_id=endpoint AND attempt=2;
 SELECT delivery_id INTO STRICT delivery FROM developer.claim_pending_webhook_deliveries(claim,1,30);
 PERFORM developer.revoke_webhook_endpoint(actor,endpoint,1);
 IF developer.webhook_dispatch_allowed(delivery,claim)
  OR NOT EXISTS(SELECT FROM developer.webhook_deliveries WHERE id=delivery AND status='failed' AND diagnostic_code='endpoint_disabled')
 THEN RAISE EXCEPTION 'Revoked endpoint retained dispatch authority'; END IF;

 FOR n IN 1..205 LOOP
  IF n=1 THEN first_id:=developer.create_credential(actor,'store:941001','btw_'||lpad(to_hex(941000+n),8,'0'),repeat('b',64),ARRAY['orders:read']);
  ELSE PERFORM developer.create_credential(actor,'store:941001','btw_'||lpad(to_hex(941000+n),8,'0'),repeat('b',64),ARRAY['orders:read']); END IF;
 END LOOP;
 IF (SELECT count(*) FROM developer.credential_page(actor,NULL,NULL,NULL))<>200
  OR (SELECT count(*) FROM developer.credential_page(actor,NULL,first_id+5,NULL))<>5
 THEN RAISE EXCEPTION 'Credential pagination failed'; END IF;
 replacement:=developer.rotate_credential(actor,first_id,1,'btw_941fffff',repeat('c',64));
 IF NOT EXISTS(SELECT FROM developer.credential_page(actor,NULL,NULL,first_id) WHERE replacement_id=(replacement->>'id')::bigint)
 THEN RAISE EXCEPTION 'Rotation linkage missing from authorized readback'; END IF;
 FOR n IN 1..201 LOOP
  PERFORM developer.create_webhook_endpoint(actor,'store:941001','https://example.invalid/hook',
   ARRAY['order.created'],repeat('a',64),'encrypted');
 END LOOP;
 IF (SELECT count(*) FROM developer.webhook_page(actor,NULL,NULL))<>200
  OR NOT EXISTS(SELECT FROM developer.webhook_page(actor,NULL,endpoint+1) WHERE id=endpoint)
 THEN RAISE EXCEPTION 'Webhook pagination failed'; END IF;
END;
$test$;
ROLLBACK;
