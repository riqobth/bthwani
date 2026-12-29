-- +goose Up
-- Each change is an explicit publication decision. Null removes a published channel.
CREATE TABLE merchants.store_business_contact_versions (
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL UNIQUE CHECK(request_id <> '00000000-0000-0000-0000-000000000000'),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 contact_only boolean NOT NULL,
 phone text CHECK(phone IS NULL OR phone ~ '^[+][1-9][0-9]{7,14}$'),
 whatsapp text CHECK(whatsapp IS NULL OR whatsapp ~ '^[+][1-9][0-9]{7,14}$'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(store_id,revision)
);
