-- +goose Up
CREATE SCHEMA scope_probe;
CREATE TABLE scope_probe.people(id bigint PRIMARY KEY);
CREATE TABLE scope_probe.stores(id bigint PRIMARY KEY, name text NOT NULL);
CREATE TABLE scope_probe.grants (
 person_id bigint NOT NULL REFERENCES scope_probe.people(id),
 store_id bigint NOT NULL REFERENCES scope_probe.stores(id),
 revoked_at timestamptz,
 PRIMARY KEY(person_id, store_id)
);
GRANT USAGE ON SCHEMA scope_probe TO scope_runtime;
GRANT SELECT ON scope_probe.stores, scope_probe.grants TO scope_runtime;
-- +goose Down
DROP TABLE scope_probe.grants;
DROP TABLE scope_probe.stores;
DROP TABLE scope_probe.people;
DROP SCHEMA scope_probe;
