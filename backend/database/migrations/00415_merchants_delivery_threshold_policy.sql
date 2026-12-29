-- +goose Up
-- Platform permissions govern which optional Store thresholds may be configured.
-- Thresholds do not authorize a delivery charge or identify its funder.
CREATE TABLE merchants.delivery_threshold_platform_policies (
 version bigint PRIMARY KEY CHECK(version BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 previous_version bigint NOT NULL CHECK(previous_version BETWEEN 0 AND 9007199254740990),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 allow_store_minimum boolean NOT NULL,
 allow_store_free_threshold boolean NOT NULL,
 published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(version=previous_version+1)
);
CREATE TABLE merchants.delivery_threshold_platform_head (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 version bigint REFERENCES merchants.delivery_threshold_platform_policies(version)
);
INSERT INTO merchants.delivery_threshold_platform_head(singleton) VALUES(true);

CREATE TABLE merchants.store_delivery_threshold_policies (
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 version bigint NOT NULL CHECK(version BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 previous_version bigint NOT NULL CHECK(previous_version BETWEEN 0 AND 9007199254740990),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 platform_version bigint NOT NULL REFERENCES merchants.delivery_threshold_platform_policies(version),
 currency text,
 minimum_minor bigint CHECK(minimum_minor BETWEEN 0 AND 9007199254740991),
 free_threshold_minor bigint CHECK(free_threshold_minor BETWEEN 0 AND 9007199254740991),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(store_id,version),
 UNIQUE(actor_id,request_id),
 CHECK((minimum_minor IS NULL AND free_threshold_minor IS NULL AND currency IS NULL)
  OR ((minimum_minor IS NOT NULL OR free_threshold_minor IS NOT NULL)
   AND currency IS NOT NULL AND currency ~ '^[A-Z]{3}$')),
 CHECK(version=previous_version+1)
);
