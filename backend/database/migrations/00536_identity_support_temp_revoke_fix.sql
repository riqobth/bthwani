-- +goose Up
-- Fix ambiguous grant_id column reference inside identity.revoke_support_temporary_access.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.revoke_support_temporary_access(subject uuid, grant_id bigint, expected_revision bigint, request_key uuid, revoke_reason text) RETURNS jsonb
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
    IF EXISTS (
        SELECT 1
        FROM identity.support_temporary_grant_events e
        WHERE e.request_id = request_key
          AND e.grant_id = g.id
          AND e.event_kind = 'revoked'
    ) THEN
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
