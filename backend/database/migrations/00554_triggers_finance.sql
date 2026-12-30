-- +goose Up
-- Settlement inserts postings in several statements. Recheck canonical evidence.
CREATE TRIGGER capture_settled_loyalty AFTER INSERT ON finance.postings
 FOR EACH ROW EXECUTE FUNCTION promotions.on_order_settlement_loyalty();
-- The refund receipt is inserted after the verified financial postings.
CREATE TRIGGER adjust_refunded_loyalty AFTER INSERT ON finance.inspected_wallet_refunds
 FOR EACH ROW EXECUTE FUNCTION promotions.on_inspected_loyalty_refund();
