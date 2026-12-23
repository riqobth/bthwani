-- +goose Up
-- Capture only recorded typed pack identities on new order lines. Do not infer
-- measurements from legacy labels or backfill historical orders.
CREATE TABLE commerce.order_pack_measurements (
 order_id bigint NOT NULL, item_id bigint NOT NULL,
 kind text NOT NULL CHECK(kind IN ('mass','volume','length')),
 base_amount bigint NOT NULL CHECK(base_amount BETWEEN 1 AND 9007199254740991),
 PRIMARY KEY(order_id,item_id),
 FOREIGN KEY(order_id,item_id) REFERENCES commerce.order_items(order_id,item_id)
);
REVOKE ALL ON commerce.order_pack_measurements FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.capture_order_pack_measurement() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 INSERT INTO commerce.order_pack_measurements(order_id,item_id,kind,base_amount)
 SELECT NEW.order_id,NEW.item_id,f.kind,f.base_amount
 FROM inventory.fixed_sale_packs f WHERE f.stock_id=NEW.catalog_stock_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_order_pack_measurement() FROM PUBLIC,scope_runtime;
CREATE TRIGGER capture_order_pack_measurement AFTER INSERT ON commerce.order_items
 FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_pack_measurement();

CREATE OR REPLACE VIEW commerce.customer_order_items AS
 SELECT l.provider_subject,oi.order_id,oi.item_id,oi.title,oi.unit,oi.unit_price_minor,oi.quantity,oi.line_total_minor,
  CASE WHEN m.item_id IS NOT NULL THEN jsonb_build_object('kind',m.kind,'baseAmount',m.base_amount) END AS pack_measurement
 FROM commerce.order_items oi
 JOIN commerce.orders o ON o.id=oi.order_id
 JOIN identity.identity_links l ON l.person_id=o.customer_person_id
 LEFT JOIN commerce.order_pack_measurements m ON m.order_id=oi.order_id AND m.item_id=oi.item_id;

CREATE OR REPLACE VIEW commerce.store_order_items AS
 SELECT l.provider_subject,oi.order_id,o.store_id,oi.item_id,oi.title,oi.unit,oi.unit_price_minor,oi.quantity,oi.line_total_minor,
  CASE WHEN m.item_id IS NOT NULL THEN jsonb_build_object('kind',m.kind,'baseAmount',m.base_amount) END AS pack_measurement
 FROM commerce.order_items oi
 JOIN commerce.orders o ON o.id=oi.order_id
 JOIN merchants.store_owners so ON so.store_id=o.store_id
 JOIN merchants.merchants merchant ON merchant.id=so.merchant_id AND merchant.state='active'
 JOIN identity.identity_links l ON l.person_id=merchant.person_id
 JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=merchant.person_id AND g.revoked_at IS NULL
 LEFT JOIN commerce.order_pack_measurements m ON m.order_id=oi.order_id AND m.item_id=oi.item_id;

CREATE OR REPLACE VIEW commerce.operator_order_items AS
 SELECT oi.order_id,oi.item_id,oi.title,oi.unit,oi.unit_price_minor,oi.quantity,oi.line_total_minor,
  CASE WHEN m.item_id IS NOT NULL THEN jsonb_build_object('kind',m.kind,'baseAmount',m.base_amount) END AS pack_measurement
 FROM commerce.order_items oi
 LEFT JOIN commerce.order_pack_measurements m ON m.order_id=oi.order_id AND m.item_id=oi.item_id;
-- +goose Down
-- Preserve captured purchase measurements through forward recovery.
