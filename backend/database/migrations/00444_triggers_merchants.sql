-- +goose Up
CREATE TRIGGER immutable_store_suspension_decision BEFORE UPDATE OR DELETE ON merchants.store_suspension_decisions
 FOR EACH ROW EXECUTE FUNCTION merchants.preserve_store_suspension_decision();
