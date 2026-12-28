-- +goose Up
CREATE TRIGGER immutable_case_reference BEFORE UPDATE ON support.cases
 FOR EACH ROW EXECUTE FUNCTION support.preserve_case_reference();
