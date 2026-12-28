-- +goose Up
-- Comparison terms belong to the catalog. The notification epoch records every
-- incompatible change, including a change that is later reversed.
CREATE OR REPLACE VIEW catalog.alertable_store_items AS
 SELECT i.id,i.store_id,p.title,i.stock_id,i.price_minor,i.currency,
  EXISTS(SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id) AS measured,
  i.unit,(SELECT measured.kind FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id) AS measure_kind
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id;
