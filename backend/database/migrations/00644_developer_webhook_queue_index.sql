-- +goose Up
-- Match the delivery claim predicate and read only the oldest eligible deadline.
CREATE INDEX webhook_deliveries_due_diagnostics_idx
 ON developer.webhook_deliveries (coalesce(next_retry_at, created_at), id)
 WHERE status='pending' AND claim_token IS NULL;

