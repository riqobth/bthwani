-- +goose Up
CREATE TRIGGER keep_management_events BEFORE UPDATE OR DELETE ON developer.management_events FOR EACH ROW EXECUTE FUNCTION developer.keep_management_events();
