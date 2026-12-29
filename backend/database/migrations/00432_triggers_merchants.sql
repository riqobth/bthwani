-- +goose Up
CREATE TRIGGER immutable_store_business_contact BEFORE UPDATE OR DELETE ON merchants.store_business_contact_versions
 FOR EACH ROW EXECUTE FUNCTION merchants.preserve_business_contact();
