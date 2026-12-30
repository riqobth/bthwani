-- +goose Up
CREATE TRIGGER immutable_synthetic_wheel_budget BEFORE UPDATE OR DELETE ON promotions.synthetic_wheel_budget_revisions
FOR EACH ROW EXECUTE FUNCTION promotions.keep_synthetic_wheel_evidence();
