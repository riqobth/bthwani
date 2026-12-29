-- +goose Up
-- Abandoned leases have unknown outcomes and consume an attempt.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.claim_pending_webhook_deliveries(claim_id uuid, batch_limit integer DEFAULT 20, lease_seconds integer DEFAULT 30) RETURNS TABLE(delivery_id bigint, endpoint_id bigint, destination_url text, signing_secret_ciphertext text, event_id text, event_type text, attempt integer, payload jsonb)
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 WITH expired AS (
  SELECT d.id FROM developer.webhook_deliveries d
  WHERE d.status='pending' AND d.claim_token IS NOT NULL AND d.claimed_until<=clock_timestamp()
  ORDER BY d.id LIMIT 100 FOR UPDATE SKIP LOCKED
 ), resolved AS (
  UPDATE developer.webhook_deliveries d SET status='unknown',diagnostic_code='lease_expired',
   claim_token=NULL,claimed_until=NULL,updated_at=clock_timestamp(),
   next_retry_at=CASE WHEN d.attempt<5 THEN clock_timestamp()+make_interval(mins=>power(2,d.attempt-1)::integer) END
  FROM expired WHERE d.id=expired.id
  RETURNING d.endpoint_id,d.event_id,d.event_type,d.attempt,d.payload,d.next_retry_at
 )
 INSERT INTO developer.webhook_deliveries(endpoint_id,event_id,event_type,attempt,status,next_retry_at,payload)
 SELECT r.endpoint_id,r.event_id,r.event_type,r.attempt+1,'pending',r.next_retry_at,r.payload
 FROM resolved r JOIN developer.webhook_endpoints e ON e.id=r.endpoint_id
 WHERE r.attempt<5 AND e.state='active'
 ON CONFLICT ON CONSTRAINT webhook_deliveries_endpoint_id_event_id_attempt_key DO NOTHING;
 RETURN QUERY
 WITH due AS (
  SELECT d.id FROM developer.webhook_deliveries d
  JOIN developer.webhook_endpoints e ON e.id=d.endpoint_id
  WHERE e.state='active' AND e.signing_secret_ciphertext IS NOT NULL
   AND d.status='pending' AND d.attempt<=5 AND d.claim_token IS NULL
   AND (d.next_retry_at IS NULL OR d.next_retry_at<=clock_timestamp())
  ORDER BY coalesce(d.next_retry_at,d.created_at),d.id
  LIMIT least(greatest(batch_limit,1),100) FOR UPDATE OF d SKIP LOCKED
 ), claimed AS (
  UPDATE developer.webhook_deliveries d SET claim_token=claim_id,
   claimed_until=clock_timestamp()+make_interval(secs=>least(greatest(lease_seconds,5),300)),
   updated_at=clock_timestamp()
  FROM due WHERE d.id=due.id
  RETURNING d.id,d.endpoint_id,d.event_id,d.event_type,d.attempt,d.payload
 )
 SELECT c.id,c.endpoint_id,e.destination_url,e.signing_secret_ciphertext,
  c.event_id,c.event_type,c.attempt,c.payload
 FROM claimed c JOIN developer.webhook_endpoints e ON e.id=c.endpoint_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.claim_pending_webhook_deliveries(claim_id uuid, batch_limit integer, lease_seconds integer) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.claim_pending_webhook_deliveries(claim_id uuid, batch_limit integer, lease_seconds integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.webhook_dispatch_allowed(delivery_id bigint, expected_claim uuid) RETURNS boolean
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM developer.webhook_deliveries d JOIN developer.webhook_endpoints e ON e.id=d.endpoint_id
  WHERE d.id=delivery_id AND d.claim_token=expected_claim AND d.status='pending'
   AND d.claimed_until>clock_timestamp() AND e.state='active');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.webhook_dispatch_allowed(delivery_id bigint, expected_claim uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.webhook_dispatch_allowed(delivery_id bigint, expected_claim uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target_scope text; next_rev bigint;
BEGIN
 SELECT e.owner_scope INTO target_scope FROM developer.webhook_endpoints e WHERE e.id=endpoint_id FOR UPDATE;
 IF target_scope IS NULL OR NOT developer.has_scope_grant(subject,'webhooks_manage',target_scope) THEN
  RAISE EXCEPTION 'Developer webhook access denied' USING ERRCODE='42501';
 END IF;
 UPDATE developer.webhook_endpoints SET state='disabled',updated_at=clock_timestamp(),revision=revision+1
 WHERE id=endpoint_id AND revision=expected_revision AND state<>'disabled' RETURNING revision INTO next_rev;
 IF NOT FOUND THEN RAISE EXCEPTION 'Webhook endpoint conflict' USING ERRCODE='PT409'; END IF;
 UPDATE developer.webhook_deliveries SET status='failed',diagnostic_code='endpoint_disabled',
  claim_token=NULL,claimed_until=NULL,next_retry_at=NULL,updated_at=clock_timestamp()
 WHERE webhook_deliveries.endpoint_id=revoke_webhook_endpoint.endpoint_id AND status='pending';
 PERFORM developer.record_management_event(subject,target_scope,'webhook.disabled',endpoint_id,next_rev);
 RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) TO scope_runtime;
