-- +goose Up
CREATE TRIGGER immutable_order_beneficiary BEFORE UPDATE OR DELETE ON finance.order_beneficiaries
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_agreement_owner_consent BEFORE UPDATE OR DELETE ON finance.agreement_owner_consents
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_funding_consent_generation BEFORE UPDATE OR DELETE ON finance.delivery_funding_consent_generations
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER guard_transferred_agreement_review BEFORE INSERT ON finance.agreement_reviews
 FOR EACH ROW EXECUTE FUNCTION finance.guard_transferred_agreement_review();

CREATE TRIGGER guard_transferred_agreement_activation BEFORE INSERT ON finance.agreement_activations
 FOR EACH ROW EXECUTE FUNCTION finance.guard_transferred_agreement_activation();
