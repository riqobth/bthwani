-- +goose Up
CREATE TRIGGER immutable_store_custody_return BEFORE UPDATE OR DELETE ON fulfillment.store_custody_return_events
 FOR EACH ROW EXECUTE FUNCTION fulfillment.preserve_store_custody_return();
