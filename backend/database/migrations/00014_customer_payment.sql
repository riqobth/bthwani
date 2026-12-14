-- +goose Up
-- Expose only the payment outcome for the customer's own orders.
CREATE OR REPLACE VIEW commerce.customer_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'') AS delivery_status,
           CASE
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || o.id::text) THEN 'released'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || o.id::text) THEN 'settled'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || o.id::text) THEN 'held'
             ELSE 'unpaid'
           END AS payment_status
    FROM commerce.orders o
    JOIN scope_probe.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.deliveries d ON d.order_id = o.id AND d.stage <> 'withdrawn';
