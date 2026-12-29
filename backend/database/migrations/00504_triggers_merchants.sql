-- +goose Up
CREATE TRIGGER immutable_store_ownership_transfer BEFORE UPDATE OR DELETE ON merchants.store_ownership_transfers
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
