-- +goose Up
-- Synthetic threshold exemptions only. These terms authorize no customer charge.
CREATE TABLE finance.delivery_funding_versions (
 id uuid PRIMARY KEY CHECK(id <> '00000000-0000-0000-0000-000000000000'),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 sponsor text NOT NULL CHECK(sponsor IN ('platform','store')),
 scope text NOT NULL DEFAULT 'synthetic_threshold_exemption' CHECK(scope='synthetic_threshold_exemption'),
 previous_version uuid REFERENCES finance.delivery_funding_versions(id),
 proposed_by bigint NOT NULL REFERENCES identity.people(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(store_id,currency,id)
);
CREATE TABLE finance.delivery_funding_consents (
 version_id uuid PRIMARY KEY REFERENCES finance.delivery_funding_versions(id),
 person_id bigint NOT NULL REFERENCES identity.people(id),
 evidence_ref uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.delivery_funding_activations (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 version_id uuid NOT NULL UNIQUE REFERENCES finance.delivery_funding_versions(id),
 request_id uuid NOT NULL UNIQUE CHECK(request_id <> '00000000-0000-0000-0000-000000000000'),
 person_id bigint NOT NULL REFERENCES identity.people(id),
 evidence_ref uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX delivery_funding_versions_scope ON finance.delivery_funding_versions(store_id,currency);
