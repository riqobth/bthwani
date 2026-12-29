-- +goose Up
CREATE TRIGGER order_safety_progress BEFORE INSERT OR UPDATE ON fulfillment.deliveries
 FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_order_safety_progress();
