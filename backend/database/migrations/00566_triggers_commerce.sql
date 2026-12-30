-- +goose Up
DROP TRIGGER capture_order_catalog_identity ON commerce.order_items;
CREATE TRIGGER capture_order_catalog_identity BEFORE INSERT OR UPDATE OF catalog_identity_version,catalog_product_id,catalog_variant_id
 ON commerce.order_items FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_catalog_identity();
