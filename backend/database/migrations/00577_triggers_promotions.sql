-- +goose Up
CREATE TRIGGER capture_first_order_scope BEFORE INSERT ON promotions.order_redemptions
 FOR EACH ROW EXECUTE FUNCTION promotions.capture_first_order_scope();
