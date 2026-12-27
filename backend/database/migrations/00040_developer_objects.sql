-- +goose Up
CREATE TABLE developer.api_credentials (
    id bigint NOT NULL,
    owner_scope text NOT NULL,
    key_prefix text NOT NULL,
    secret_hash text NOT NULL,
    scopes text[] NOT NULL,
    state text DEFAULT 'active'::text NOT NULL,
    expires_at timestamp with time zone,
    revision bigint DEFAULT 1 NOT NULL,
    created_by bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    revoked_at timestamp with time zone,
    CONSTRAINT api_credentials_check CHECK (((state = 'revoked'::text) = (revoked_at IS NOT NULL))),
    CONSTRAINT api_credentials_key_prefix_check CHECK ((key_prefix ~ '^btw_[0-9a-f]{8}$'::text)),
    CONSTRAINT api_credentials_owner_scope_check CHECK (((char_length(owner_scope) >= 1) AND (char_length(owner_scope) <= 128))),
    CONSTRAINT api_credentials_revision_check CHECK ((revision >= 1)),
    CONSTRAINT api_credentials_scopes_check CHECK (((cardinality(scopes) >= 1) AND (cardinality(scopes) <= 32))),
    CONSTRAINT api_credentials_secret_hash_check CHECK ((secret_hash ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT api_credentials_state_check CHECK ((state = ANY (ARRAY['active'::text, 'rotated'::text, 'revoked'::text])))
);

ALTER TABLE developer.api_credentials ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME developer.api_credentials_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE developer.grants (
    person_id bigint NOT NULL,
    capability text NOT NULL,
    granted_by bigint,
    granted_at timestamp with time zone DEFAULT now() NOT NULL,
    revoked_at timestamp with time zone,
    CONSTRAINT grants_capability_check CHECK ((capability = ANY (ARRAY['credentials_manage'::text, 'webhooks_manage'::text, 'diagnostics_read'::text])))
);

CREATE TABLE developer.scope_grants (
    person_id bigint NOT NULL,
    capability text NOT NULL,
    owner_scope text NOT NULL,
    granted_at timestamp with time zone DEFAULT now() NOT NULL,
    revoked_at timestamp with time zone,
    CONSTRAINT scope_grants_owner_scope_check CHECK (((char_length(owner_scope) >= 1) AND (char_length(owner_scope) <= 128)))
);

CREATE TABLE developer.webhook_deliveries (
    id bigint NOT NULL,
    endpoint_id bigint NOT NULL,
    event_id text NOT NULL,
    event_type text NOT NULL,
    attempt integer DEFAULT 1 NOT NULL,
    status text NOT NULL,
    http_status integer,
    diagnostic_code text,
    next_retry_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT webhook_deliveries_attempt_check CHECK ((attempt >= 1)),
    CONSTRAINT webhook_deliveries_diagnostic_code_check CHECK (((diagnostic_code IS NULL) OR (char_length(diagnostic_code) <= 256))),
    CONSTRAINT webhook_deliveries_event_id_check CHECK (((char_length(event_id) >= 1) AND (char_length(event_id) <= 128))),
    CONSTRAINT webhook_deliveries_event_type_check CHECK (((char_length(event_type) >= 1) AND (char_length(event_type) <= 128))),
    CONSTRAINT webhook_deliveries_http_status_check CHECK (((http_status IS NULL) OR ((http_status >= 100) AND (http_status <= 599)))),
    CONSTRAINT webhook_deliveries_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'delivered'::text, 'failed'::text, 'unknown'::text])))
);

ALTER TABLE developer.webhook_deliveries ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME developer.webhook_deliveries_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE developer.webhook_endpoints (
    id bigint NOT NULL,
    owner_scope text NOT NULL,
    destination_url text NOT NULL,
    events text[] NOT NULL,
    signing_secret_hash text NOT NULL,
    state text DEFAULT 'active'::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_by bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT webhook_endpoints_destination_url_check CHECK (((char_length(destination_url) >= 8) AND (char_length(destination_url) <= 2048))),
    CONSTRAINT webhook_endpoints_events_check CHECK (((cardinality(events) >= 1) AND (cardinality(events) <= 64))),
    CONSTRAINT webhook_endpoints_owner_scope_check CHECK (((char_length(owner_scope) >= 1) AND (char_length(owner_scope) <= 128))),
    CONSTRAINT webhook_endpoints_revision_check CHECK ((revision >= 1)),
    CONSTRAINT webhook_endpoints_signing_secret_hash_check CHECK ((signing_secret_hash ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT webhook_endpoints_state_check CHECK ((state = ANY (ARRAY['active'::text, 'disabled'::text])))
);

ALTER TABLE developer.webhook_endpoints ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME developer.webhook_endpoints_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
