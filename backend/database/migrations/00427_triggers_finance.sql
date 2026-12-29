-- +goose Up
CREATE TRIGGER immutable_delivery_funding_versions BEFORE UPDATE OR DELETE ON finance.delivery_funding_versions
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_delivery_funding_consents BEFORE UPDATE OR DELETE ON finance.delivery_funding_consents
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_delivery_funding_activations BEFORE UPDATE OR DELETE ON finance.delivery_funding_activations
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
