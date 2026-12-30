-- +goose Up
CREATE TRIGGER immutable_platform_offer_versions BEFORE UPDATE OR DELETE ON finance.platform_offer_versions
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_platform_offer_consents BEFORE UPDATE OR DELETE ON finance.platform_offer_consents
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_platform_offer_activations BEFORE UPDATE OR DELETE ON finance.platform_offer_activations
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_platform_offer_revocations BEFORE UPDATE OR DELETE ON finance.platform_offer_revocations
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_platform_offer_allocations BEFORE UPDATE OR DELETE ON finance.platform_offer_allocations
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
CREATE TRIGGER immutable_platform_offer_refunds BEFORE UPDATE OR DELETE ON finance.platform_offer_refunds
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
