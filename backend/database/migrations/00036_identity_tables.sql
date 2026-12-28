-- +goose Up

CREATE SEQUENCE identity.person_id_seq
    START WITH 10000
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
CREATE TABLE identity.store_staff_grants (
    store_id bigint NOT NULL,
    person_id bigint NOT NULL,
    role text NOT NULL,
    granted_by bigint NOT NULL,
    revoked_at timestamp with time zone,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT store_staff_grants_revision_check CHECK ((revision >= 1)),
    CONSTRAINT store_staff_grants_role_check CHECK ((role = ANY (ARRAY['manager'::text, 'orders'::text, 'catalog'::text])))
);

CREATE TABLE identity.identity_links (
    provider_subject uuid NOT NULL,
    person_id bigint NOT NULL
);
GRANT SELECT ON TABLE identity.identity_links TO scope_runtime;

CREATE TABLE identity.store_access_grants (
    person_id bigint CONSTRAINT grants_person_id_not_null NOT NULL,
    store_id bigint CONSTRAINT grants_store_id_not_null NOT NULL,
    revoked_at timestamp with time zone
);
GRANT SELECT ON TABLE identity.store_access_grants TO scope_runtime;

CREATE TABLE identity.people (
    id bigint NOT NULL
);

CREATE TABLE identity.retired_subjects (
    provider_subject uuid NOT NULL,
    retired_at timestamp with time zone DEFAULT now() NOT NULL
);
