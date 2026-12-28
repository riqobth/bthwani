-- +goose Up
-- Decision #296: Captain appeal path within the unified support appeal flow preserving the original decision.
CREATE TABLE support.captain_appeals (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
    captain_person_id bigint NOT NULL REFERENCES identity.people(id),
    request_id uuid NOT NULL CHECK (request_id <> '00000000-0000-0000-0000-000000000000'::uuid),
    target_type text NOT NULL CHECK (target_type IN ('rating', 'decision', 'delivery_review', 'ride_decision')),
    target_ref text NOT NULL CHECK (char_length(target_ref) BETWEEN 1 AND 120 AND target_ref = btrim(target_ref) AND target_ref !~ '[[:cntrl:]]'),
    original_decision text NOT NULL CHECK (char_length(original_decision) BETWEEN 1 AND 1000 AND original_decision = btrim(original_decision) AND original_decision !~ '[[:cntrl:]]'),
    reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 1000 AND reason = btrim(reason) AND reason !~ '[[:cntrl:]]'),
    state text NOT NULL DEFAULT 'submitted' CHECK (state IN ('submitted', 'under_review', 'upheld', 'overturned')),
    outcome_note text CHECK (outcome_note IS NULL OR (char_length(outcome_note) BETWEEN 1 AND 1000 AND outcome_note = btrim(outcome_note) AND outcome_note !~ '[[:cntrl:]]')),
    reviewed_by bigint REFERENCES identity.people(id),
    reviewed_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT captain_appeals_idempotency_key UNIQUE (captain_person_id, request_id),
    CONSTRAINT captain_appeals_resolution_check CHECK (
        (state IN ('submitted', 'under_review') AND reviewed_by IS NULL AND reviewed_at IS NULL AND outcome_note IS NULL)
        OR
        (state IN ('upheld', 'overturned') AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL AND outcome_note IS NOT NULL)
    )
);

CREATE UNIQUE INDEX captain_appeals_active_target_idx
    ON support.captain_appeals (captain_person_id, target_type, target_ref)
    WHERE state IN ('submitted', 'under_review');

CREATE INDEX captain_appeals_state_id_idx
    ON support.captain_appeals (state, id DESC);

-- +goose StatementBegin
CREATE FUNCTION support.preserve_captain_appeal_original() RETURNS trigger
    LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Captain appeals cannot be deleted' USING ERRCODE = '23514';
    END IF;
    IF NEW.id IS DISTINCT FROM OLD.id
        OR NEW.captain_person_id IS DISTINCT FROM OLD.captain_person_id
        OR NEW.request_id IS DISTINCT FROM OLD.request_id
        OR NEW.target_type IS DISTINCT FROM OLD.target_type
        OR NEW.target_ref IS DISTINCT FROM OLD.target_ref
        OR NEW.original_decision IS DISTINCT FROM OLD.original_decision
        OR NEW.reason IS DISTINCT FROM OLD.reason
        OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
        RAISE EXCEPTION 'Original captain appeal decision and details are immutable' USING ERRCODE = '23514';
    END IF;
    IF OLD.state IN ('upheld', 'overturned') THEN
        RAISE EXCEPTION 'Resolved captain appeals are immutable' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.preserve_captain_appeal_original() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.captain_appeal_json(a support.captain_appeals) RETURNS jsonb
    LANGUAGE sql STABLE SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
    SELECT jsonb_build_object(
        'id', a.id,
        'captainPersonId', a.captain_person_id,
        'targetType', a.target_type,
        'targetRef', a.target_ref,
        'originalDecision', a.original_decision,
        'reason', a.reason,
        'state', a.state,
        'outcomeNote', a.outcome_note,
        'reviewedBy', a.reviewed_by,
        'reviewedAt', a.reviewed_at,
        'createdAt', a.created_at,
        'updatedAt', a.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.captain_appeal_json(a support.captain_appeals) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.submit_captain_appeal(subject uuid, request_key uuid, p_target_type text, p_target_ref text, p_original_decision text, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE
    actor bigint;
    existing support.captain_appeals%ROWTYPE;
    inserted support.captain_appeals%ROWTYPE;
BEGIN
    actor := support.actor(subject, false);
    IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
    IF NOT EXISTS (SELECT 1 FROM fulfillment.captains WHERE person_id = actor) THEN
        RETURN '403'::jsonb;
    END IF;
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
        OR p_target_type IS NULL OR p_target_type NOT IN ('rating', 'decision', 'delivery_review', 'ride_decision')
        OR p_target_ref IS NULL OR char_length(p_target_ref) NOT BETWEEN 1 AND 120 OR p_target_ref <> btrim(p_target_ref) OR p_target_ref ~ '[[:cntrl:]]'
        OR p_original_decision IS NULL OR char_length(p_original_decision) NOT BETWEEN 1 AND 1000 OR p_original_decision <> btrim(p_original_decision) OR p_original_decision ~ '[[:cntrl:]]'
        OR p_reason IS NULL OR char_length(p_reason) NOT BETWEEN 1 AND 1000 OR p_reason <> btrim(p_reason) OR p_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('captain_appeal_req:' || actor::text || ':' || request_key::text, 0));
    SELECT * INTO existing FROM support.captain_appeals
     WHERE captain_person_id = actor AND request_id = request_key;
    IF FOUND THEN
        IF existing.target_type <> p_target_type
            OR existing.target_ref <> p_target_ref
            OR existing.original_decision <> p_original_decision
            OR existing.reason <> p_reason THEN
            RETURN '409'::jsonb;
        END IF;
        RETURN support.captain_appeal_json(existing);
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('captain_appeal_target:' || actor::text || ':' || p_target_type || ':' || p_target_ref, 0));
    IF EXISTS (
        SELECT 1 FROM support.captain_appeals
         WHERE captain_person_id = actor
           AND target_type = p_target_type
           AND target_ref = p_target_ref
           AND state IN ('submitted', 'under_review')
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO support.captain_appeals (
        captain_person_id, request_id, target_type, target_ref, original_decision, reason
    ) VALUES (
        actor, request_key, p_target_type, p_target_ref, p_original_decision, p_reason
    ) RETURNING * INTO inserted;

    RETURN support.captain_appeal_json(inserted);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.submit_captain_appeal(subject uuid, request_key uuid, p_target_type text, p_target_ref text, p_original_decision text, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.submit_captain_appeal(subject uuid, request_key uuid, p_target_type text, p_target_ref text, p_original_decision text, p_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.list_captain_appeals(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE
    actor bigint;
    result jsonb;
BEGIN
    actor := support.actor(subject, false);
    IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
    IF NOT EXISTS (SELECT 1 FROM fulfillment.captains WHERE person_id = actor) THEN
        RETURN '403'::jsonb;
    END IF;
    IF before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991 THEN
        RETURN '400'::jsonb;
    END IF;

    WITH page AS MATERIALIZED (
        SELECT * FROM support.captain_appeals
         WHERE captain_person_id = actor
           AND (before_id IS NULL OR id < before_id)
         ORDER BY id DESC
         LIMIT 21
    )
    SELECT jsonb_build_object(
        'items', coalesce((SELECT jsonb_agg(support.captain_appeal_json(p) ORDER BY p.id DESC)
                             FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p), '[]'::jsonb),
        'more', (SELECT count(*) > 20 FROM page)
    ) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.list_captain_appeals(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.list_captain_appeals(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.operator_list_captain_appeals(subject uuid, before_id bigint, filter_state text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE
    result jsonb;
BEGIN
    IF support.actor(subject, true) IS NULL THEN RETURN '403'::jsonb; END IF;
    IF before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991 THEN
        RETURN '400'::jsonb;
    END IF;
    IF filter_state IS NOT NULL AND filter_state NOT IN ('submitted', 'under_review', 'upheld', 'overturned') THEN
        RETURN '400'::jsonb;
    END IF;

    WITH page AS MATERIALIZED (
        SELECT * FROM support.captain_appeals
         WHERE (filter_state IS NULL OR state = filter_state)
           AND (before_id IS NULL OR id < before_id)
         ORDER BY id DESC
         LIMIT 51
    )
    SELECT jsonb_build_object(
        'items', coalesce((SELECT jsonb_agg(support.captain_appeal_json(p) ORDER BY p.id DESC)
                             FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p), '[]'::jsonb),
        'more', (SELECT count(*) > 50 FROM page)
    ) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.operator_list_captain_appeals(subject uuid, before_id bigint, filter_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.operator_list_captain_appeals(subject uuid, before_id bigint, filter_state text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.operator_review_captain_appeal(subject uuid, appeal_id bigint, next_state text, p_outcome_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE
    actor bigint;
    a support.captain_appeals%ROWTYPE;
    updated support.captain_appeals%ROWTYPE;
BEGIN
    actor := support.actor(subject, true);
    IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
    IF appeal_id IS NULL OR appeal_id NOT BETWEEN 1 AND 9007199254740991
        OR next_state IS NULL OR next_state NOT IN ('under_review', 'upheld', 'overturned') THEN
        RETURN '400'::jsonb;
    END IF;
    IF next_state = 'under_review' AND p_outcome_note IS NOT NULL THEN
        RETURN '400'::jsonb;
    END IF;
    IF next_state IN ('upheld', 'overturned') AND (
        p_outcome_note IS NULL OR char_length(p_outcome_note) NOT BETWEEN 1 AND 1000
        OR p_outcome_note <> btrim(p_outcome_note) OR p_outcome_note ~ '[[:cntrl:]]'
    ) THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO a FROM support.captain_appeals WHERE id = appeal_id FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF next_state = 'under_review' THEN
        IF a.state <> 'submitted' THEN RETURN '409'::jsonb; END IF;
        UPDATE support.captain_appeals
           SET state = 'under_review',
               updated_at = clock_timestamp()
         WHERE id = appeal_id
         RETURNING * INTO updated;
    ELSE
        IF a.state NOT IN ('submitted', 'under_review') THEN RETURN '409'::jsonb; END IF;
        UPDATE support.captain_appeals
           SET state = next_state,
               outcome_note = p_outcome_note,
               reviewed_by = actor,
               reviewed_at = clock_timestamp(),
               updated_at = clock_timestamp()
         WHERE id = appeal_id
         RETURNING * INTO updated;
    END IF;

    RETURN support.captain_appeal_json(updated);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.operator_review_captain_appeal(subject uuid, appeal_id bigint, next_state text, p_outcome_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.operator_review_captain_appeal(subject uuid, appeal_id bigint, next_state text, p_outcome_note text) TO scope_runtime;
