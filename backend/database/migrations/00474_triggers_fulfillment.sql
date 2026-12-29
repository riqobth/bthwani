-- +goose Up
CREATE TRIGGER aa_guard_unsafe_delivery_pickup BEFORE UPDATE OF stage ON fulfillment.deliveries
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_unsafe_delivery_pickup();
