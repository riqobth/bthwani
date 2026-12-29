-- +goose Up
CREATE TRIGGER immutable_loyalty_entries
    BEFORE UPDATE OR DELETE ON promotions.loyalty_entries
    FOR EACH ROW EXECUTE FUNCTION promotions.keep_loyalty_evidence();

CREATE TRIGGER immutable_campaign_budget_reservations
    BEFORE UPDATE OR DELETE ON promotions.campaign_budget_reservations
    FOR EACH ROW EXECUTE FUNCTION promotions.keep_loyalty_evidence();
