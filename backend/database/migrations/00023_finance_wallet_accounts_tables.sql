-- +goose Up

CREATE TABLE finance.synthetic_captain_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL
);

CREATE TABLE finance.synthetic_captain_wallet_versions (
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL,
    wallet_ref uuid NOT NULL,
    request_id uuid,
    CONSTRAINT synthetic_captain_wallet_versions_check CHECK (((version = 0) = (request_id IS NULL))),
    CONSTRAINT synthetic_captain_wallet_versions_version_check CHECK (((version >= 0) AND (version <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.synthetic_customer_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL,
    CONSTRAINT synthetic_customer_wallet_bindings_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_customer_wallet_bindings_wallet_ref_check CHECK ((wallet_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_customer_wallet_versions (
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL,
    wallet_ref uuid NOT NULL,
    request_id uuid NOT NULL,
    CONSTRAINT synthetic_customer_wallet_versions_version_check CHECK (((version >= 1) AND (version <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.synthetic_merchant_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint NOT NULL
);

CREATE TABLE finance.synthetic_merchant_wallet_versions (
    merchant_id bigint NOT NULL,
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL,
    wallet_ref uuid NOT NULL,
    request_id uuid,
    CONSTRAINT synthetic_merchant_wallet_versions_check CHECK (((version = 0) = (request_id IS NULL))),
    CONSTRAINT synthetic_merchant_wallet_versions_version_check CHECK (((version >= 0) AND (version <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.synthetic_wallet_owners (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL,
    role text NOT NULL,
    CONSTRAINT synthetic_wallet_owners_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_wallet_owners_role_check CHECK ((role = ANY (ARRAY['customer'::text, 'merchant'::text, 'captain'::text]))),
    CONSTRAINT synthetic_wallet_owners_wallet_ref_check CHECK ((wallet_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
);
