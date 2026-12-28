-- +goose Up

CREATE TABLE finance.synthetic_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    role text NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint,
    CONSTRAINT synthetic_wallet_bindings_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_wallet_bindings_role_check CHECK ((role = ANY (ARRAY['customer'::text, 'merchant'::text, 'captain'::text]))),
    CONSTRAINT synthetic_wallet_bindings_role_merchant_check CHECK (((role = 'merchant'::text) = (merchant_id IS NOT NULL))),
    CONSTRAINT synthetic_wallet_bindings_wallet_ref_check CHECK ((wallet_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_wallet_versions (
    role text NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint,
    provider text NOT NULL,
    version bigint NOT NULL,
    wallet_ref uuid NOT NULL,
    request_id uuid,
    CONSTRAINT synthetic_wallet_versions_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_wallet_versions_role_check CHECK ((role = ANY (ARRAY['customer'::text, 'merchant'::text, 'captain'::text]))),
    CONSTRAINT synthetic_wallet_versions_role_merchant_check CHECK (((role = 'merchant'::text) = (merchant_id IS NOT NULL))),
    CONSTRAINT synthetic_wallet_versions_version_check CHECK (((version >= 0) AND (version <= '9007199254740991'::bigint))),
    CONSTRAINT synthetic_wallet_versions_customer_version_check CHECK (((role <> 'customer'::text) OR ((version >= 1) AND (request_id IS NOT NULL)))),
    CONSTRAINT synthetic_wallet_versions_request_check CHECK (((role = 'customer'::text) OR ((version = 0) = (request_id IS NULL))))
);
