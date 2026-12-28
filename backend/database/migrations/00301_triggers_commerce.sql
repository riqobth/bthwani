-- +goose Up
CREATE TRIGGER capture_store_policies AFTER INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.capture_store_policies();
