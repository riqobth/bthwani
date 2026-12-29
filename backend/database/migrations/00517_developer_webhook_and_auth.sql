-- +goose Up
SET LOCAL check_function_bodies = off;

ALTER TABLE developer.webhook_endpoints
    ADD COLUMN IF NOT EXISTS signing_secret_ciphertext text;

ALTER TABLE developer.webhook_deliveries
    ADD COLUMN IF NOT EXISTS payload jsonb,
    ADD COLUMN IF NOT EXISTS claim_token uuid,
    ADD COLUMN IF NOT EXISTS claimed_until timestamp with time zone;

DROP FUNCTION IF EXISTS developer.create_webhook_endpoint(uuid, text, text, text[], text);

-- +goose StatementBegin
CREATE FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text, target_signing_secret_ciphertext text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_id bigint;
    new_id bigint;
BEGIN
    IF NOT developer.has_scope_grant(subject, 'webhooks_manage', target_owner_scope) THEN
        RAISE EXCEPTION 'Developer webhook write denied' USING ERRCODE='42501';
    END IF;
    IF target_signing_secret_ciphertext IS NULL OR char_length(target_signing_secret_ciphertext) = 0 THEN
        RAISE EXCEPTION 'Missing encrypted signing secret' USING ERRCODE='22023';
    END IF;
    SELECT l.person_id INTO actor_id
    FROM identity.identity_links l
    WHERE l.provider_subject = subject;

    INSERT INTO developer.webhook_endpoints
        (owner_scope, destination_url, events, signing_secret_hash, signing_secret_ciphertext, created_by)
    VALUES
        (target_owner_scope, target_url, target_events, target_signing_secret_hash, target_signing_secret_ciphertext, actor_id)
    RETURNING id INTO new_id;
    RETURN new_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text, target_signing_secret_ciphertext text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text, target_signing_secret_ciphertext text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.list_webhook_endpoints(subject uuid, target_scope text DEFAULT NULL::text) RETURNS TABLE(id bigint, owner_scope text, destination_url text, events text[], state text, revision bigint, created_at timestamp with time zone, updated_at timestamp with time zone)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NOT developer.has_grant(subject, 'webhooks_manage') THEN
        RAISE EXCEPTION 'Developer webhook access denied' USING ERRCODE='42501';
    END IF;
    RETURN QUERY
    SELECT e.id, e.owner_scope, e.destination_url, e.events, e.state, e.revision, e.created_at, e.updated_at
    FROM developer.webhook_endpoints e
    WHERE (target_scope IS NULL OR e.owner_scope = target_scope)
      AND developer.has_scope_grant(subject, 'webhooks_manage', e.owner_scope)
    ORDER BY e.id DESC
    LIMIT 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.list_webhook_endpoints(subject uuid, target_scope text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.list_webhook_endpoints(subject uuid, target_scope text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    target_scope text;
    next_rev bigint;
BEGIN
    SELECT e.owner_scope INTO target_scope
    FROM developer.webhook_endpoints e
    WHERE e.id = endpoint_id
    FOR UPDATE;
    IF target_scope IS NULL OR NOT developer.has_scope_grant(subject, 'webhooks_manage', target_scope) THEN
        RAISE EXCEPTION 'Developer webhook access denied' USING ERRCODE='42501';
    END IF;
    UPDATE developer.webhook_endpoints
    SET state = 'disabled', updated_at = clock_timestamp(), revision = revision + 1
    WHERE id = endpoint_id AND revision = expected_revision AND state <> 'disabled'
    RETURNING revision INTO next_rev;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Webhook endpoint conflict' USING ERRCODE='PT409';
    END IF;
    RETURN next_rev;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.revoke_webhook_endpoint(subject uuid, endpoint_id bigint, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.lookup_api_credential(target_key_prefix text) RETURNS TABLE(id bigint, owner_scope text, key_prefix text, secret_hash text, scopes text[], state text, expires_at timestamp with time zone, revision bigint)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT c.id, c.owner_scope, c.key_prefix, c.secret_hash, c.scopes, c.state, c.expires_at, c.revision
    FROM developer.api_credentials c
    WHERE c.key_prefix = target_key_prefix
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.lookup_api_credential(target_key_prefix text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.lookup_api_credential(target_key_prefix text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.enqueue_webhook_delivery(target_owner_scope text, target_event_id text, target_event_type text, target_payload jsonb) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    inserted_count integer;
BEGIN
    INSERT INTO developer.webhook_deliveries
        (endpoint_id, event_id, event_type, attempt, status, next_retry_at, payload)
    SELECT e.id, target_event_id, target_event_type, 1, 'pending', clock_timestamp(), target_payload
    FROM developer.webhook_endpoints e
    WHERE e.owner_scope = target_owner_scope
      AND e.state = 'active'
      AND e.signing_secret_ciphertext IS NOT NULL
      AND target_event_type = ANY(e.events)
    ON CONFLICT (endpoint_id, event_id, attempt) DO NOTHING;
    GET DIAGNOSTICS inserted_count = ROW_COUNT;
    RETURN inserted_count;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.enqueue_webhook_delivery(target_owner_scope text, target_event_id text, target_event_type text, target_payload jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.enqueue_webhook_delivery(target_owner_scope text, target_event_id text, target_event_type text, target_payload jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.claim_pending_webhook_deliveries(claim_id uuid, batch_limit integer DEFAULT 20, lease_seconds integer DEFAULT 30) RETURNS TABLE(delivery_id bigint, endpoint_id bigint, destination_url text, signing_secret_ciphertext text, event_id text, event_type text, attempt integer, payload jsonb)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RETURN QUERY
    WITH due AS (
        SELECT d.id
        FROM developer.webhook_deliveries d
        JOIN developer.webhook_endpoints e ON e.id = d.endpoint_id
        WHERE e.state = 'active'
          AND e.signing_secret_ciphertext IS NOT NULL
          AND d.status = 'pending'
          AND (d.next_retry_at IS NULL OR d.next_retry_at <= clock_timestamp())
          AND (d.claimed_until IS NULL OR d.claimed_until <= clock_timestamp())
        ORDER BY COALESCE(d.next_retry_at, d.created_at) ASC, d.id ASC
        LIMIT LEAST(GREATEST(batch_limit, 1), 100)
        FOR UPDATE OF d SKIP LOCKED
    ), claimed AS (
        UPDATE developer.webhook_deliveries d
        SET claim_token = claim_id,
            claimed_until = clock_timestamp() + make_interval(secs => LEAST(GREATEST(lease_seconds, 5), 300)),
            updated_at = clock_timestamp()
        FROM due
        WHERE d.id = due.id
        RETURNING d.id, d.endpoint_id, d.event_id, d.event_type, d.attempt, d.payload
    )
    SELECT c.id, c.endpoint_id, e.destination_url, e.signing_secret_ciphertext,
           c.event_id, c.event_type, c.attempt, c.payload
    FROM claimed c
    JOIN developer.webhook_endpoints e ON e.id = c.endpoint_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.claim_pending_webhook_deliveries(claim_id uuid, batch_limit integer, lease_seconds integer) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.claim_pending_webhook_deliveries(claim_id uuid, batch_limit integer, lease_seconds integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.record_webhook_delivery_result(delivery_id bigint, expected_claim uuid, new_status text, new_http_status integer DEFAULT NULL::integer, new_diagnostic_code text DEFAULT NULL::text, next_attempt_at timestamp with time zone DEFAULT NULL::timestamp with time zone) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    row_rec developer.webhook_deliveries%ROWTYPE;
BEGIN
    UPDATE developer.webhook_deliveries
    SET status = new_status,
        http_status = new_http_status,
        diagnostic_code = new_diagnostic_code,
        next_retry_at = next_attempt_at,
        claim_token = NULL,
        claimed_until = NULL,
        updated_at = clock_timestamp()
    WHERE id = delivery_id
      AND claim_token = expected_claim
      AND status = 'pending'
    RETURNING * INTO row_rec;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    IF new_status IN ('failed', 'unknown')
       AND next_attempt_at IS NOT NULL
       AND row_rec.attempt < 5 THEN
        INSERT INTO developer.webhook_deliveries
            (endpoint_id, event_id, event_type, attempt, status, next_retry_at, payload)
        VALUES
            (row_rec.endpoint_id, row_rec.event_id, row_rec.event_type, row_rec.attempt + 1, 'pending', next_attempt_at, row_rec.payload)
        ON CONFLICT (endpoint_id, event_id, attempt) DO NOTHING;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.record_webhook_delivery_result(delivery_id bigint, expected_claim uuid, new_status text, new_http_status integer, new_diagnostic_code text, next_attempt_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.record_webhook_delivery_result(delivery_id bigint, expected_claim uuid, new_status text, new_http_status integer, new_diagnostic_code text, next_attempt_at timestamp with time zone) TO scope_runtime;
