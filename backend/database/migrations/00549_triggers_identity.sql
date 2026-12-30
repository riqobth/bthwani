-- +goose Up
-- +goose StatementBegin
CREATE TRIGGER support_store_access_reads_immutable BEFORE UPDATE OR DELETE
 ON identity.support_store_access_reads FOR EACH ROW EXECUTE FUNCTION identity.keep_support_temp_grant_events();
-- +goose StatementEnd

CREATE TRIGGER store_support_access_requests_immutable
 BEFORE UPDATE OR DELETE ON identity.store_support_access_requests
 FOR EACH ROW EXECUTE FUNCTION identity.keep_support_temp_grant_events();
