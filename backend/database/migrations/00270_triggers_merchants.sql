-- +goose Up

CREATE TRIGGER clear_store_discovery_location AFTER UPDATE OF revision, stage, city, address ON merchants.store_drafts FOR EACH ROW EXECUTE FUNCTION merchants.clear_store_discovery_location();

CREATE TRIGGER store_availability_init AFTER INSERT ON merchants.stores FOR EACH ROW EXECUTE FUNCTION merchants.ensure_store_availability();
