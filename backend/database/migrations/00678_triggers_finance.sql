-- +goose Up
CREATE TRIGGER immutable_parcel_payment_policy BEFORE UPDATE OR DELETE ON finance.parcel_payment_policies
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_parcel_payment BEFORE UPDATE OR DELETE ON finance.parcel_payments
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_parcel_payment_result BEFORE UPDATE OR DELETE ON finance.parcel_payment_results
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
