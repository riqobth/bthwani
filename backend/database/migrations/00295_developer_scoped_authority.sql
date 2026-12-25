-- +goose Up
-- Developer grants also require an explicit owner scope. Existing grants do not
-- imply access to any tenant. Provision scope grants through the protected owner.
CREATE TABLE developer.scope_grants (
    person_id bigint NOT NULL,
    capability text NOT NULL,
    owner_scope text NOT NULL CHECK (char_length(owner_scope) BETWEEN 1 AND 128),
    granted_at timestamptz NOT NULL DEFAULT now(),
    revoked_at timestamptz,
    PRIMARY KEY (person_id, capability, owner_scope),
    FOREIGN KEY (person_id, capability) REFERENCES developer.grants(person_id, capability)
);
REVOKE ALL ON developer.scope_grants FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.has_scope_grant(subject uuid, cap text, target_scope text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT developer.has_grant(subject, cap) AND EXISTS (
        SELECT FROM identity.identity_links l JOIN developer.scope_grants g ON g.person_id=l.person_id
        WHERE l.provider_subject=subject AND g.capability=cap AND g.owner_scope=target_scope
          AND g.revoked_at IS NULL
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.has_scope_grant(uuid,text,text) FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.list_credentials(subject uuid, target_scope text DEFAULT NULL)
RETURNS TABLE(id bigint, owner_scope text, key_prefix text, scopes text[], state text,
    expires_at timestamptz, revision bigint, created_at timestamptz, revoked_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    IF NOT developer.has_grant(subject,'credentials_manage') THEN
        RAISE EXCEPTION 'Developer credential access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY SELECT c.id,c.owner_scope,c.key_prefix,c.scopes,c.state,c.expires_at,c.revision,c.created_at,c.revoked_at
    FROM developer.api_credentials c
    WHERE (target_scope IS NULL OR c.owner_scope=target_scope)
      AND developer.has_scope_grant(subject,'credentials_manage',c.owner_scope)
    ORDER BY c.id DESC LIMIT 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.list_redacted_deliveries(subject uuid, target_endpoint bigint DEFAULT NULL, before_id bigint DEFAULT NULL)
RETURNS TABLE(id bigint, endpoint_id bigint, event_id text, event_type text, attempt integer,
    status text, http_status integer, diagnostic_code text, next_retry_at timestamptz,
    created_at timestamptz, updated_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    IF NOT developer.has_grant(subject,'diagnostics_read') THEN
        RAISE EXCEPTION 'Developer diagnostics access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY SELECT d.id,d.endpoint_id,d.event_id,d.event_type,d.attempt,d.status,d.http_status,
        d.diagnostic_code,d.next_retry_at,d.created_at,d.updated_at
    FROM developer.webhook_deliveries d JOIN developer.webhook_endpoints e ON e.id=d.endpoint_id
    WHERE (target_endpoint IS NULL OR d.endpoint_id=target_endpoint)
      AND (before_id IS NULL OR d.id<before_id)
      AND developer.has_scope_grant(subject,'diagnostics_read',e.owner_scope)
    ORDER BY d.id DESC LIMIT 100;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.create_credential(
    subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text,
    target_scopes text[], target_expires_at timestamptz DEFAULT NULL
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor_id bigint; new_id bigint;
BEGIN
    IF NOT developer.has_scope_grant(subject,'credentials_manage',target_owner_scope) THEN
        RAISE EXCEPTION 'Developer credential write denied' USING ERRCODE='42501';
    END IF;
    SELECT person_id INTO actor_id FROM identity.identity_links WHERE provider_subject=subject;
    INSERT INTO developer.api_credentials(owner_scope,key_prefix,secret_hash,scopes,expires_at,created_by)
    VALUES(target_owner_scope,target_key_prefix,target_secret_hash,target_scopes,target_expires_at,actor_id)
    RETURNING id INTO new_id;
    RETURN new_id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE target_scope text; next_rev bigint;
BEGIN
    SELECT owner_scope INTO target_scope FROM developer.api_credentials WHERE id=credential_id FOR UPDATE;
    IF target_scope IS NULL OR NOT developer.has_scope_grant(subject,'credentials_manage',target_scope) THEN
        RAISE EXCEPTION 'Developer credential access denied' USING ERRCODE='42501';
    END IF;
    UPDATE developer.api_credentials SET state='revoked',revoked_at=clock_timestamp(),revision=revision+1
    WHERE id=credential_id AND revision=expected_revision AND state<>'revoked' RETURNING revision INTO next_rev;
    IF NOT FOUND THEN RAISE EXCEPTION 'Credential conflict' USING ERRCODE='PT409'; END IF;
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd

-- Registration remains disabled until signing-key recovery is available.
-- The previous hash-only registration cannot produce signatures after restart.
REVOKE EXECUTE ON FUNCTION developer.create_webhook_endpoint(uuid,text,text,text[],text) FROM scope_runtime;
GRANT USAGE ON SCHEMA developer TO scope_runtime;
