-- +goose Up
CREATE TRIGGER capture_order_on_way_marker AFTER INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_on_way_marker();
CREATE TRIGGER preserve_order_on_way_request BEFORE UPDATE OR DELETE ON commerce.order_on_way_requests
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_order_on_way_request();
