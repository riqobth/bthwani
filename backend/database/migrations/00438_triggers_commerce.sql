-- +goose Up
CREATE TRIGGER capture_store_preparation_estimate AFTER INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.capture_store_preparation_estimate();
CREATE TRIGGER immutable_order_store_preparation_estimate BEFORE UPDATE OR DELETE ON commerce.order_store_preparation_estimates
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_order_store_preparation_estimate();
