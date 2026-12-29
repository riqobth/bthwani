-- +goose Up
CREATE TRIGGER preserve_order_store_identity BEFORE UPDATE OF store_id ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_order_store_identity();
