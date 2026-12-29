-- +goose Up
CREATE TRIGGER immutable_gift_credit_events BEFORE UPDATE OR DELETE ON finance.gift_credit_events
 FOR EACH ROW EXECUTE FUNCTION finance.keep_gift_credit_evidence();
