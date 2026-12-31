BEGIN;
UPDATE developer.webhook_endpoints SET state='disabled' WHERE state='active';
INSERT INTO identity.people(id) VALUES (918010);
INSERT INTO developer.webhook_endpoints
 (id,owner_scope,destination_url,events,signing_secret_hash,signing_secret_ciphertext,created_by)
 OVERRIDING SYSTEM VALUE VALUES
 (918010,'synthetic','https://example.invalid',ARRAY['order.created'],repeat('a',64),'synthetic',918010);
INSERT INTO developer.webhook_deliveries
 (endpoint_id,event_id,event_type,status,attempt,next_retry_at,claim_token,payload)
 VALUES
 (918010,'future','order.created','pending',1,statement_timestamp()+interval '1 hour',NULL,'{}'),
 (918010,'claimed','order.created','pending',1,statement_timestamp()-interval '2 hours','00000000-0000-4000-8000-000000918010','{}'),
 (918010,'exhausted','order.created','pending',6,statement_timestamp()-interval '3 hours',NULL,'{}');
DO $$ BEGIN
 IF platform.webhook_queue_diagnostics() IS NOT NULL THEN RAISE EXCEPTION 'Non-due work reported'; END IF;
END $$;
INSERT INTO developer.webhook_deliveries
 (endpoint_id,event_id,event_type,status,attempt,next_retry_at,payload)
 VALUES (918010,'due','order.created','pending',1,statement_timestamp()-interval '90 seconds','{}');
DO $$ DECLARE age double precision; BEGIN
 age:=platform.webhook_queue_diagnostics();
 IF age IS NULL OR age<90 OR age>100 THEN RAISE EXCEPTION 'Incorrect due age: %',age; END IF;
 UPDATE developer.webhook_endpoints SET state='disabled' WHERE id=918010;
 IF platform.webhook_queue_diagnostics() IS NOT NULL THEN RAISE EXCEPTION 'Disabled endpoint reported'; END IF;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 BEGIN
  PERFORM platform.webhook_queue_diagnostics();
  RAISE EXCEPTION 'Runtime unexpectedly has diagnostics permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END $$;
ROLLBACK;
