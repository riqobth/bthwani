-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION platform.webhook_queue_diagnostics() RETURNS double precision
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT (
  SELECT greatest(0, extract(epoch FROM (statement_timestamp()-coalesce(d.next_retry_at,d.created_at))))::double precision
  FROM developer.webhook_deliveries d
  JOIN developer.webhook_endpoints e ON e.id=d.endpoint_id
  WHERE d.status='pending' AND d.claim_token IS NULL AND d.attempt<=5
   AND e.state='active' AND e.signing_secret_ciphertext IS NOT NULL
   AND (d.next_retry_at IS NULL OR d.next_retry_at<=statement_timestamp())
  ORDER BY coalesce(d.next_retry_at,d.created_at),d.id LIMIT 1
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION platform.webhook_queue_diagnostics() FROM PUBLIC;
