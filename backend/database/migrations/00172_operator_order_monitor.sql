-- +goose Up
-- Read-only operational projection. Customer identity, addresses and custody
-- proof are deliberately excluded. Assignment remains owned by Fulfillment.
-- Support status lookup and delivery-stage lookup at their owning tables.
CREATE INDEX operator_orders_status_id_idx ON commerce.orders(status,id DESC);
CREATE INDEX operator_deliveries_stage_order_idx ON fulfillment.deliveries(stage,order_id DESC);

-- Fulfillment owns the progress semantics and the captain reference.
CREATE VIEW fulfillment.operator_delivery_monitor AS
SELECT p.order_id, p.stage, d.captain_id
FROM fulfillment.delivery_progress p
JOIN fulfillment.deliveries d ON d.order_id=p.order_id;

CREATE VIEW commerce.operator_order_monitor AS
SELECT o.id, o.store_id, s.name AS store_name, o.status, o.currency, o.total_minor,
       o.revision, o.created_at, o.handover_method, o.delivery_source,
       d.stage AS delivery_stage,
       d.captain_id
FROM commerce.orders o
JOIN merchants.stores s ON s.id=o.store_id
LEFT JOIN fulfillment.operator_delivery_monitor d ON d.order_id=o.id;
GRANT SELECT ON commerce.operator_order_monitor TO scope_runtime;
