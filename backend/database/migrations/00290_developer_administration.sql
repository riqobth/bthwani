-- +goose Up
-- Developer administration schema (#89, specs/327-operator-developer-admin).
-- Dedicated grants are separated from ordinary Operator admission and policies.
-- Secrets are stored as SHA-256 digests only; plaintext secrets are never persisted.
CREATE SCHEMA developer;
REVOKE ALL ON SCHEMA developer FROM PUBLIC, scope_runtime;

CREATE TABLE developer.grants (
    person_id bigint NOT NULL REFERENCES identity.people(id),
    capability text NOT NULL CHECK (capability IN ('credentials_manage', 'webhooks_manage', 'diagnostics_read')),
    granted_by bigint REFERENCES identity.people(id),
    granted_at timestamptz NOT NULL DEFAULT now(),
    revoked_at timestamptz,
    PRIMARY KEY (person_id, capability)
);
REVOKE ALL ON TABLE developer.grants FROM PUBLIC, scope_runtime;

CREATE TABLE developer.api_credentials (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_scope text NOT NULL CHECK (char_length(owner_scope) BETWEEN 1 AND 128),
    key_prefix text NOT NULL UNIQUE CHECK (key_prefix ~ '^btw_[0-9a-f]{8}$'),
    secret_hash text NOT NULL CHECK (secret_hash ~ '^[0-9a-f]{64}$'),
    scopes text[] NOT NULL CHECK (cardinality(scopes) BETWEEN 1 AND 32),
    state text NOT NULL DEFAULT 'active' CHECK (state IN ('active', 'rotated', 'revoked')),
    expires_at timestamptz,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_by bigint NOT NULL REFERENCES identity.people(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    revoked_at timestamptz,
    CHECK ((state = 'revoked') = (revoked_at IS NOT NULL))
);
CREATE INDEX api_credentials_owner_scope_idx ON developer.api_credentials (owner_scope, state);
REVOKE ALL ON TABLE developer.api_credentials FROM PUBLIC, scope_runtime;

CREATE TABLE developer.webhook_endpoints (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_scope text NOT NULL CHECK (char_length(owner_scope) BETWEEN 1 AND 128),
    destination_url text NOT NULL CHECK (char_length(destination_url) BETWEEN 8 AND 2048),
    events text[] NOT NULL CHECK (cardinality(events) BETWEEN 1 AND 64),
    signing_secret_hash text NOT NULL CHECK (signing_secret_hash ~ '^[0-9a-f]{64}$'),
    state text NOT NULL DEFAULT 'active' CHECK (state IN ('active', 'disabled')),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_by bigint NOT NULL REFERENCES identity.people(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX webhook_endpoints_owner_scope_idx ON developer.webhook_endpoints (owner_scope, state);
REVOKE ALL ON TABLE developer.webhook_endpoints FROM PUBLIC, scope_runtime;

CREATE TABLE developer.webhook_deliveries (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    endpoint_id bigint NOT NULL REFERENCES developer.webhook_endpoints(id),
    event_id text NOT NULL CHECK (char_length(event_id) BETWEEN 1 AND 128),
    event_type text NOT NULL CHECK (char_length(event_type) BETWEEN 1 AND 128),
    attempt integer NOT NULL DEFAULT 1 CHECK (attempt >= 1),
    status text NOT NULL CHECK (status IN ('pending', 'delivered', 'failed', 'unknown')),
    http_status integer CHECK (http_status IS NULL OR http_status BETWEEN 100 AND 599),
    diagnostic_code text CHECK (diagnostic_code IS NULL OR char_length(diagnostic_code) <= 256),
    next_retry_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (endpoint_id, event_id, attempt)
);
CREATE INDEX webhook_deliveries_status_retry_idx ON developer.webhook_deliveries (status, next_retry_at);
REVOKE ALL ON TABLE developer.webhook_deliveries FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.has_grant(subject uuid, required_capability text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT EXISTS (
        SELECT FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        JOIN developer.grants g ON g.person_id = l.person_id
          AND g.capability = required_capability
          AND g.revoked_at IS NULL
        WHERE l.provider_subject = subject
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.has_grant(uuid, text) FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.list_credentials(subject uuid, target_scope text DEFAULT NULL)
RETURNS TABLE(
    id bigint,
    owner_scope text,
    key_prefix text,
    scopes text[],
    state text,
    expires_at timestamptz,
    revision bigint,
    created_at timestamptz,
    revoked_at timestamptz
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    IF NOT developer.has_grant(subject, 'credentials_manage') THEN
        RAISE EXCEPTION 'Developer credential access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY
    SELECT c.id, c.owner_scope, c.key_prefix, c.scopes, c.state,
           c.expires_at, c.revision, c.created_at, c.revoked_at
    FROM developer.api_credentials c
    WHERE target_scope IS NULL OR c.owner_scope = target_scope
    ORDER BY c.id DESC
    LIMIT 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.list_credentials(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION developer.list_credentials(uuid, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.list_redacted_deliveries(subject uuid, target_endpoint bigint DEFAULT NULL, before_id bigint DEFAULT NULL)
RETURNS TABLE(
    id bigint,
    endpoint_id bigint,
    event_id text,
    event_type text,
    attempt integer,
    status text,
    http_status integer,
    diagnostic_code text,
    next_retry_at timestamptz,
    created_at timestamptz,
    updated_at timestamptz
) LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    IF NOT developer.has_grant(subject, 'diagnostics_read') THEN
        RAISE EXCEPTION 'Developer diagnostics access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY
    SELECT d.id, d.endpoint_id, d.event_id, d.event_type, d.attempt,
           d.status, d.http_status, d.diagnostic_code, d.next_retry_at,
           d.created_at, d.updated_at
    FROM developer.webhook_deliveries d
    WHERE (target_endpoint IS NULL OR d.endpoint_id = target_endpoint)
      AND (before_id IS NULL OR d.id < before_id)
    ORDER BY d.id DESC
    LIMIT 100;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.list_redacted_deliveries(uuid, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION developer.list_redacted_deliveries(uuid, bigint, bigint) TO scope_runtime;
