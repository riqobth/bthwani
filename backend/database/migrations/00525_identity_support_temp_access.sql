-- +goose Up
-- Scoped, time-bounded, read-only temporary support access (#53, #59).
-- Every grant and revocation is immutably audited. Read-only is enforced at DB level.
CREATE TABLE identity.support_temporary_grants (
    id bigserial PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE CHECK (request_id <> '00000000-0000-0000-0000-000000000000'::uuid),
    support_person_id bigint NOT NULL REFERENCES identity.people(id),
    target_person_id bigint NOT NULL REFERENCES identity.people(id),
    granted_by_person_id bigint NOT NULL REFERENCES identity.people(id),
    scope_kind text NOT NULL CHECK (scope_kind IN ('account', 'order', 'store')),
    scope_id bigint NOT NULL CHECK (scope_id >= 1 AND scope_id <= 9007199254740991),
    read_only boolean NOT NULL DEFAULT true CHECK (read_only = true),
    reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 240 AND reason = btrim(reason) AND reason !~ '[[:cntrl:]]'),
    expires_at timestamptz NOT NULL,
    revoked_at timestamptz,
    revoked_by_person_id bigint REFERENCES identity.people(id),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT support_temp_grants_expiry_window CHECK (expires_at > created_at AND expires_at <= created_at + interval '4 hours'),
    CONSTRAINT support_temp_grants_revoke_pair CHECK ((revoked_at IS NULL) = (revoked_by_person_id IS NULL))
);

CREATE INDEX support_temporary_grants_lookup_idx
    ON identity.support_temporary_grants(support_person_id, scope_kind, scope_id)
    WHERE revoked_at IS NULL;

CREATE TABLE identity.support_temporary_grant_events (
    id bigserial PRIMARY KEY,
    grant_id bigint NOT NULL REFERENCES identity.support_temporary_grants(id),
    request_id uuid NOT NULL UNIQUE CHECK (request_id <> '00000000-0000-0000-0000-000000000000'::uuid),
    actor_person_id bigint NOT NULL REFERENCES identity.people(id),
    event_kind text NOT NULL CHECK (event_kind IN ('granted', 'revoked')),
    reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 240 AND reason = btrim(reason) AND reason !~ '[[:cntrl:]]'),
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- +goose StatementBegin
CREATE FUNCTION identity.keep_support_temp_grant_events() RETURNS trigger
    LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
    RAISE EXCEPTION 'Support temporary access audit events are immutable' USING ERRCODE = '55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.keep_support_temp_grant_events() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.support_temp_grant_json(g identity.support_temporary_grants) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT jsonb_build_object(
        'id', g.id,
        'requestId', g.request_id,
        'supportPersonId', g.support_person_id,
        'targetPersonId', g.target_person_id,
        'grantedByPersonId', g.granted_by_person_id,
        'scopeKind', g.scope_kind,
        'scopeId', g.scope_id,
        'readOnly', g.read_only,
        'reason', g.reason,
        'expiresAt', g.expires_at,
        'revokedAt', g.revoked_at,
        'revision', g.revision,
        'state', CASE
            WHEN g.revoked_at IS NOT NULL THEN 'revoked'
            WHEN g.expires_at <= clock_timestamp() THEN 'expired'
            ELSE 'active'
        END,
        'createdAt', g.created_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.support_temp_grant_json(g identity.support_temporary_grants) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.support_temp_operator_person(subject uuid) RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
    SELECT o.person_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.support_temp_operator_person(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.grant_support_temporary_access(subject uuid, request_key uuid, target_support_person bigint, target_person bigint, target_scope_kind text, target_scope_id bigint, ttl_seconds integer, grant_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    g identity.support_temporary_grants%ROWTYPE;
    now_ts timestamptz := clock_timestamp();
BEGIN
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR target_support_person IS NULL OR target_support_person < 1
       OR target_person IS NULL OR target_person < 1
       OR target_scope_kind IS NULL OR target_scope_kind NOT IN ('account', 'order', 'store')
       OR target_scope_id IS NULL OR target_scope_id NOT BETWEEN 1 AND 9007199254740991
       OR ttl_seconds IS NULL OR ttl_seconds NOT BETWEEN 60 AND 14400
       OR grant_reason IS NULL OR char_length(grant_reason) NOT BETWEEN 1 AND 240
       OR grant_reason <> btrim(grant_reason) OR grant_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('identity:support-temp-grant:' || request_key::text, 0));
    actor := identity.support_temp_operator_person(subject);
    IF actor IS NULL THEN
        SELECT l.person_id INTO actor
        FROM identity.identity_links l
        WHERE l.provider_subject = subject AND l.person_id = target_person
        LIMIT 1;
        IF actor IS NULL THEN
            RETURN '403'::jsonb;
        END IF;
    END IF;
    SELECT * INTO g FROM identity.support_temporary_grants WHERE request_id = request_key;
    IF FOUND THEN
        IF (g.support_person_id, g.target_person_id, g.scope_kind, g.scope_id, g.granted_by_person_id, g.reason)
           IS DISTINCT FROM (target_support_person, target_person, target_scope_kind, target_scope_id, actor, grant_reason) THEN
            RETURN '409'::jsonb;
        END IF;
        RETURN identity.support_temp_grant_json(g);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM identity.people WHERE id = target_support_person)
       OR NOT EXISTS (SELECT 1 FROM identity.people WHERE id = target_person) THEN
        RETURN '404'::jsonb;
    END IF;
    INSERT INTO identity.support_temporary_grants(
        request_id, support_person_id, target_person_id, granted_by_person_id,
        scope_kind, scope_id, read_only, reason, expires_at, created_at
    ) VALUES (
        request_key, target_support_person, target_person, actor,
        target_scope_kind, target_scope_id, true, grant_reason,
        now_ts + make_interval(secs => ttl_seconds), now_ts
    ) RETURNING * INTO g;
    INSERT INTO identity.support_temporary_grant_events(grant_id, request_id, actor_person_id, event_kind, reason)
    VALUES (g.id, request_key, actor, 'granted', grant_reason);
    RETURN identity.support_temp_grant_json(g);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.grant_support_temporary_access(subject uuid, request_key uuid, target_support_person bigint, target_person bigint, target_scope_kind text, target_scope_id bigint, ttl_seconds integer, grant_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.grant_support_temporary_access(subject uuid, request_key uuid, target_support_person bigint, target_person bigint, target_scope_kind text, target_scope_id bigint, ttl_seconds integer, grant_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.revoke_support_temporary_access(subject uuid, grant_id bigint, expected_revision bigint, request_key uuid, revoke_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    g identity.support_temporary_grants%ROWTYPE;
BEGIN
    IF grant_id IS NULL OR grant_id < 1
       OR expected_revision IS NULL OR expected_revision < 1
       OR request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR revoke_reason IS NULL OR char_length(revoke_reason) NOT BETWEEN 1 AND 240
       OR revoke_reason <> btrim(revoke_reason) OR revoke_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('identity:support-temp-revoke:' || request_key::text, 0));
    SELECT * INTO g FROM identity.support_temporary_grants WHERE id = grant_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;
    actor := identity.support_temp_operator_person(subject);
    IF actor IS NULL THEN
        SELECT l.person_id INTO actor
        FROM identity.identity_links l
        WHERE l.provider_subject = subject AND l.person_id IN (g.target_person_id, g.granted_by_person_id)
        LIMIT 1;
        IF actor IS NULL THEN
            RETURN '403'::jsonb;
        END IF;
    END IF;
    IF EXISTS (SELECT 1 FROM identity.support_temporary_grant_events WHERE request_id = request_key AND grant_id = g.id AND event_kind = 'revoked') THEN
        RETURN identity.support_temp_grant_json(g);
    END IF;
    IF g.revoked_at IS NOT NULL OR g.revision <> expected_revision THEN
        RETURN '409'::jsonb;
    END IF;
    UPDATE identity.support_temporary_grants
       SET revoked_at = clock_timestamp(),
           revoked_by_person_id = actor,
           revision = g.revision + 1
     WHERE id = g.id
     RETURNING * INTO g;
    INSERT INTO identity.support_temporary_grant_events(grant_id, request_id, actor_person_id, event_kind, reason)
    VALUES (g.id, request_key, actor, 'revoked', revoke_reason);
    RETURN identity.support_temp_grant_json(g);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.revoke_support_temporary_access(subject uuid, grant_id bigint, expected_revision bigint, request_key uuid, revoke_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.revoke_support_temporary_access(subject uuid, grant_id bigint, expected_revision bigint, request_key uuid, revoke_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.verify_support_temporary_access(subject uuid, target_scope_kind text, target_scope_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    support_person bigint;
    g identity.support_temporary_grants%ROWTYPE;
BEGIN
    IF target_scope_kind IS NULL OR target_scope_kind NOT IN ('account', 'order', 'store')
       OR target_scope_id IS NULL OR target_scope_id NOT BETWEEN 1 AND 9007199254740991 THEN
        RETURN '400'::jsonb;
    END IF;
    SELECT l.person_id INTO support_person FROM identity.identity_links l WHERE l.provider_subject = subject LIMIT 1;
    IF support_person IS NULL THEN
        RETURN '403'::jsonb;
    END IF;
    SELECT * INTO g
    FROM identity.support_temporary_grants
    WHERE support_person_id = support_person
      AND scope_kind = target_scope_kind
      AND scope_id = target_scope_id
      AND revoked_at IS NULL
      AND expires_at > clock_timestamp()
    ORDER BY expires_at DESC, id DESC
    LIMIT 1;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;
    RETURN identity.support_temp_grant_json(g);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.verify_support_temporary_access(subject uuid, target_scope_kind text, target_scope_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.verify_support_temporary_access(subject uuid, target_scope_kind text, target_scope_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.list_support_temporary_access(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    op_person bigint;
    self_person bigint;
BEGIN
    op_person := identity.support_temp_operator_person(subject);
    IF op_person IS NOT NULL THEN
        RETURN COALESCE((
            SELECT jsonb_agg(identity.support_temp_grant_json(g) ORDER BY g.id DESC)
            FROM (SELECT * FROM identity.support_temporary_grants ORDER BY id DESC LIMIT 100) g
        ), '[]'::jsonb);
    END IF;
    SELECT l.person_id INTO self_person FROM identity.identity_links l WHERE l.provider_subject = subject LIMIT 1;
    IF self_person IS NULL THEN
        RETURN '403'::jsonb;
    END IF;
    RETURN COALESCE((
        SELECT jsonb_agg(identity.support_temp_grant_json(g) ORDER BY g.id DESC)
        FROM (
            SELECT * FROM identity.support_temporary_grants
            WHERE target_person_id = self_person OR support_person_id = self_person OR granted_by_person_id = self_person
            ORDER BY id DESC LIMIT 100
        ) g
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.list_support_temporary_access(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.list_support_temporary_access(subject uuid) TO scope_runtime;
