-- +goose Up
CREATE TRIGGER immutable_store_preparation_estimate BEFORE UPDATE OR DELETE ON merchants.store_preparation_estimates
 FOR EACH ROW EXECUTE FUNCTION merchants.preserve_store_preparation_estimate();
