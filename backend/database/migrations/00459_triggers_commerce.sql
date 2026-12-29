-- +goose Up
CREATE TRIGGER stop_order_location_on_hold AFTER INSERT ON commerce.order_safety_commands
 FOR EACH ROW EXECUTE FUNCTION fulfillment.stop_order_location_on_hold();
