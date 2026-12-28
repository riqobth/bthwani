-- +goose Up
CREATE TRIGGER immutable_product_report_review BEFORE UPDATE OR DELETE ON catalog.product_report_reviews
 FOR EACH ROW EXECUTE FUNCTION catalog.preserve_product_report_review();
