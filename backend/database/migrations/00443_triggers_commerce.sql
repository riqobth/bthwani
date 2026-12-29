-- +goose Up
CREATE TRIGGER require_store_order_eligibility BEFORE INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.require_store_order_eligibility();
