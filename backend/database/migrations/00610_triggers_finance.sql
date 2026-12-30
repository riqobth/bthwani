-- +goose Up
CREATE TRIGGER immutable_synthetic_delivery_budget BEFORE UPDATE OR DELETE ON finance.synthetic_delivery_budgets
 FOR EACH ROW EXECUTE FUNCTION finance.keep_synthetic_delivery_funding();
CREATE TRIGGER immutable_synthetic_delivery_budget_revision BEFORE UPDATE OR DELETE ON finance.synthetic_delivery_budget_revisions
 FOR EACH ROW EXECUTE FUNCTION finance.keep_synthetic_delivery_funding();
CREATE TRIGGER immutable_synthetic_delivery_sponsorship BEFORE UPDATE OR DELETE ON finance.synthetic_delivery_sponsorships
 FOR EACH ROW EXECUTE FUNCTION finance.keep_synthetic_delivery_funding();
CREATE TRIGGER immutable_synthetic_delivery_release BEFORE UPDATE OR DELETE ON finance.synthetic_delivery_sponsorship_releases
 FOR EACH ROW EXECUTE FUNCTION finance.keep_synthetic_delivery_funding();
