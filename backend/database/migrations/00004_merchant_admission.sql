-- +goose Up
-- A provider link or an existing read grant never confers ownership or admission.
CREATE SCHEMA merchants;
CREATE TABLE merchants.merchants (
    id bigint PRIMARY KEY,
    person_id bigint NOT NULL UNIQUE REFERENCES scope_probe.people(id),
    state text NOT NULL CHECK (state IN ('pending', 'active', 'suspended'))
);
CREATE TABLE merchants.store_owners (
    store_id bigint PRIMARY KEY REFERENCES scope_probe.stores(id),
    merchant_id bigint NOT NULL REFERENCES merchants.merchants(id)
);
GRANT USAGE ON SCHEMA merchants TO scope_runtime;
GRANT SELECT ON merchants.merchants, merchants.store_owners TO scope_runtime;
