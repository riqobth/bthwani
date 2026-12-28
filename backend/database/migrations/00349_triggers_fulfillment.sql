-- +goose Up
CREATE TRIGGER guard_delivery_scheduled_assignment BEFORE INSERT OR UPDATE OF captain_id,stage ON fulfillment.deliveries
 FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_scheduled_assignment();
