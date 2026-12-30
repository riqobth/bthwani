-- +goose Up
CREATE TRIGGER capture_order_catalog_identity BEFORE INSERT OR UPDATE OF catalog_identity_version
 ON commerce.order_items FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_catalog_identity();
