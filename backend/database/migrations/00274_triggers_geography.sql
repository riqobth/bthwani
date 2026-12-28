-- +goose Up

CREATE TRIGGER clear_changed_address_pin BEFORE UPDATE OF address, service_area_id ON geography.customer_addresses FOR EACH ROW EXECUTE FUNCTION geography.clear_changed_address_pin();
