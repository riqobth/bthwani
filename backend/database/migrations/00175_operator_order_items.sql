-- +goose Up
-- Immutable purchase snapshots only. The HTTP owner checks Operator access
-- before using this projection. No customer or custody data is included.
CREATE VIEW commerce.operator_order_items AS
SELECT order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor
FROM commerce.order_items;
GRANT SELECT ON commerce.operator_order_items TO scope_runtime;
