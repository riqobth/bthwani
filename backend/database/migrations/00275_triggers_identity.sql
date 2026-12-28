-- +goose Up

CREATE TRIGGER remember_retired_subject AFTER DELETE ON identity.identity_links FOR EACH ROW EXECUTE FUNCTION identity.remember_retired_subject();
