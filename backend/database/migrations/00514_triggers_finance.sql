-- +goose Up
CREATE TRIGGER guard_accounting_period_insert BEFORE INSERT ON finance.accounting_periods FOR EACH ROW EXECUTE FUNCTION finance.guard_accounting_period_insert();
