-- +goose Up
CREATE TRIGGER require_transfer_evidence BEFORE INSERT ON merchants.store_ownership_transfers
 FOR EACH ROW EXECUTE FUNCTION merchants.require_transfer_evidence();
CREATE TRIGGER immutable_transfer_proposals BEFORE UPDATE OR DELETE ON merchants.store_transfer_proposals
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_transfer_consents BEFORE UPDATE OR DELETE ON merchants.store_transfer_consents
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
