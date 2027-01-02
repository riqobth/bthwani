-- +goose Up
CREATE TRIGGER immutable_pickup_commission_remittance BEFORE UPDATE OR DELETE ON finance.pickup_commission_remittances
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
