-- +goose Up
CREATE TRIGGER capture_order_beneficiary AFTER INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION finance.capture_order_beneficiary();
