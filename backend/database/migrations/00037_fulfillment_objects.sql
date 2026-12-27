-- +goose Up
CREATE VIEW fulfillment.operator_delivery_monitor AS
 SELECT p.order_id,
    p.stage,
    d.captain_id
   FROM (fulfillment.delivery_progress p
     JOIN fulfillment.deliveries d ON ((d.order_id = p.order_id)));
