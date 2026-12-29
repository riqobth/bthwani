-- +goose Up
CREATE TRIGGER capture_order_preparation_marker AFTER INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_preparation_marker();
CREATE TRIGGER preserve_order_preparation_notes BEFORE UPDATE OR DELETE ON commerce.order_preparation_notes
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_order_preparation_notes();
