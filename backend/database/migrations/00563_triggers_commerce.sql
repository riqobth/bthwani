-- +goose Up
CREATE TRIGGER capture_order_gift_marker AFTER INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_gift_marker();
CREATE TRIGGER preserve_order_gift BEFORE UPDATE OR DELETE ON commerce.order_gifts
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_order_gift();
