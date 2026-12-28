-- +goose Up
CREATE TRIGGER immutable_responsibility_review BEFORE DELETE OR UPDATE ON support.responsibility_reviews
 FOR EACH ROW EXECUTE FUNCTION support.preserve_responsibility_review();
