-- +goose Up

CREATE TABLE fulfillment.vehicle_policy_publishers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE fulfillment.vehicle_service_policies (
    service text NOT NULL,
    version bigint NOT NULL,
    policy jsonb NOT NULL,
    published_by bigint NOT NULL,
    published_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_service_policies_version_check CHECK ((version > 0))
);

CREATE TABLE fulfillment.vehicle_service_policy_heads (
    service text NOT NULL,
    version bigint DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_service_policy_heads_service_check CHECK ((service = ANY (ARRAY['store'::text, 'ride'::text, 'parcel'::text, 'shopping'::text]))),
    CONSTRAINT vehicle_service_policy_heads_version_check CHECK ((version >= 0))
);

INSERT INTO fulfillment.vehicle_service_policy_heads (service, version, updated_at) VALUES
	('store', 0, CURRENT_TIMESTAMP),
	('ride', 0, CURRENT_TIMESTAMP),
	('parcel', 0, CURRENT_TIMESTAMP),
	('shopping', 0, CURRENT_TIMESTAMP);
