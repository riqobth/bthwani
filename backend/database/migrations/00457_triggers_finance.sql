-- +goose Up
CREATE TRIGGER order_safety_posting BEFORE INSERT ON finance.journal_entries
 FOR EACH ROW EXECUTE FUNCTION finance.guard_order_safety_posting();
