-- +goose Up
CREATE TABLE identity.identity_links (
    provider_subject uuid NOT NULL,
    person_id bigint NOT NULL
);

CREATE TABLE identity.store_access_grants (
    person_id bigint CONSTRAINT grants_person_id_not_null NOT NULL,
    store_id bigint CONSTRAINT grants_store_id_not_null NOT NULL,
    revoked_at timestamp with time zone
);
