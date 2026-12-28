-- +goose Up

CREATE TRIGGER immutable_accounting_period BEFORE DELETE OR UPDATE ON finance.accounting_periods FOR EACH ROW EXECUTE FUNCTION finance.guard_accounting_periods();

CREATE TRIGGER guard_closed_period_journal BEFORE INSERT OR DELETE OR UPDATE ON finance.journal_entries FOR EACH ROW EXECUTE FUNCTION finance.guard_closed_period_journal();

CREATE TRIGGER guard_closed_period_postings BEFORE INSERT OR DELETE OR UPDATE ON finance.postings FOR EACH ROW EXECUTE FUNCTION finance.guard_closed_period_postings();
