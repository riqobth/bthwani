-- +goose Up
CREATE TRIGGER immutable_support_temporary_grant_events
    BEFORE UPDATE OR DELETE ON identity.support_temporary_grant_events
    FOR EACH ROW EXECUTE FUNCTION identity.keep_support_temp_grant_events();
