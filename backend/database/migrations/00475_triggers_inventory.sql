-- +goose Up
CREATE TRIGGER guard_unsafe_reservation_consumption BEFORE UPDATE OF state ON inventory.reservations
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_unsafe_reservation_consumption();
CREATE TRIGGER capture_bundle_lot_inputs AFTER UPDATE OF result ON inventory.bundle_assemblies
 FOR EACH ROW EXECUTE FUNCTION inventory.capture_bundle_lot_inputs();
