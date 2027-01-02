-- +goose Up
CREATE TRIGGER immutable_store_pickup_cash_receipt BEFORE UPDATE OR DELETE ON finance.store_pickup_cash_receipts
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
