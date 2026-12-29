-- +goose Up
-- Store estimates are informational and never establish an arrival promise.
CREATE TABLE merchants.store_preparation_estimates (
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL UNIQUE CHECK(request_id <> '00000000-0000-0000-0000-000000000000'),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 minutes integer CHECK(minutes>0),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(store_id,revision)
);
