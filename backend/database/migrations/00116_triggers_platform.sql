-- +goose Up
CREATE TRIGGER clear_changed_address_pin BEFORE UPDATE OF address, service_area_id ON geography.customer_addresses FOR EACH ROW EXECUTE FUNCTION geography.clear_changed_address_pin();

CREATE TRIGGER remember_retired_subject AFTER DELETE ON identity.identity_links FOR EACH ROW EXECUTE FUNCTION identity.remember_retired_subject();

CREATE TRIGGER support_notify_reply AFTER INSERT ON support.messages FOR EACH ROW EXECUTE FUNCTION support.notify_reply();

CREATE TRIGGER support_notify_resolution AFTER UPDATE OF state ON support.cases FOR EACH ROW EXECUTE FUNCTION support.notify_resolution();
