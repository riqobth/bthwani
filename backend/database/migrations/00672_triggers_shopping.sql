-- +goose Up
CREATE TRIGGER capture_shopping_quote_terms AFTER INSERT ON shopping.quotes
 FOR EACH ROW EXECUTE FUNCTION finance.capture_shopping_quote_terms();
CREATE TRIGGER guard_shopping_payment BEFORE UPDATE OF state ON shopping.requests
 FOR EACH ROW EXECUTE FUNCTION finance.guard_shopping_payment();
CREATE TRIGGER refund_cancelled_shopping AFTER UPDATE OF state ON shopping.requests
 FOR EACH ROW EXECUTE FUNCTION finance.refund_cancelled_shopping();
CREATE TRIGGER guard_paid_shopping_quote BEFORE INSERT ON shopping.quotes
 FOR EACH ROW EXECUTE FUNCTION finance.guard_paid_shopping_quote();
