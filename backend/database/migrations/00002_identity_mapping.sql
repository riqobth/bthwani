-- +goose Up
CREATE TABLE scope_probe.identity_links (
 provider_subject uuid PRIMARY KEY,
 person_id bigint NOT NULL UNIQUE REFERENCES scope_probe.people(id)
);
GRANT SELECT ON scope_probe.identity_links TO scope_runtime;
-- +goose Down
DROP TABLE scope_probe.identity_links;
