-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION developer.create_credential(subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text, target_scopes text[], target_expires_at timestamp with time zone DEFAULT NULL::timestamp with time zone) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION developer.create_credential(subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text, target_scopes text[], target_expires_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.create_credential(subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text, target_scopes text[], target_expires_at timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_id bigint;
    new_id bigint;
BEGIN
    IF NOT developer.has_grant(subject, 'webhooks_manage') THEN
        RAISE EXCEPTION 'Developer webhook write denied' USING ERRCODE='42501';
    END IF;
    SELECT l.person_id INTO actor_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;

    INSERT INTO developer.webhook_endpoints
        (owner_scope, destination_url, events, signing_secret_hash, created_by)
    VALUES
        (target_owner_scope, target_url, target_events, target_signing_secret_hash, actor_id)
    RETURNING id INTO new_id;
    RETURN new_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION developer.has_grant(subject uuid, required_capability text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION developer.has_grant(subject uuid, required_capability text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION developer.has_scope_grant(subject uuid, cap text, target_scope text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT developer.has_grant(subject, cap) AND EXISTS (
        SELECT FROM identity.identity_links l JOIN developer.scope_grants g ON g.person_id=l.person_id
        WHERE l.provider_subject=subject AND g.capability=cap AND g.owner_scope=target_scope
          AND g.revoked_at IS NULL
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.has_scope_grant(subject uuid, cap text, target_scope text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION developer.list_credentials(subject uuid, target_scope text DEFAULT NULL::text) RETURNS TABLE(id bigint, owner_scope text, key_prefix text, scopes text[], state text, expires_at timestamp with time zone, revision bigint, created_at timestamp with time zone, revoked_at timestamp with time zone)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION developer.list_credentials(subject uuid, target_scope text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.list_credentials(subject uuid, target_scope text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.list_redacted_deliveries(subject uuid, target_endpoint bigint DEFAULT NULL::bigint, before_id bigint DEFAULT NULL::bigint) RETURNS TABLE(id bigint, endpoint_id bigint, event_id text, event_type text, attempt integer, status text, http_status integer, diagnostic_code text, next_retry_at timestamp with time zone, created_at timestamp with time zone, updated_at timestamp with time zone)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION developer.list_redacted_deliveries(subject uuid, target_endpoint bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.list_redacted_deliveries(subject uuid, target_endpoint bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint) TO scope_runtime;
