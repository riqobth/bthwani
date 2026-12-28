-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #273: Captain work shifts linked to Captain eligibility and availability.
-- Enforces non-overlapping scheduled/active shifts per Captain via transaction-scoped
-- advisory lock and caps shift duration at 16 hours as a safety invariant.

CREATE TABLE fulfillment.captain_shifts (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    state text NOT NULL CHECK (state IN ('scheduled', 'active', 'completed', 'cancelled')),
    note text CHECK (
        note IS NULL OR (
            char_length(note) BETWEEN 1 AND 240
            AND note = btrim(note)
            AND note !~ '[[:cntrl:]]'
        )
    ),
    created_by bigint NOT NULL REFERENCES identity.people(id),
    revision integer NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT captain_shifts_time_order CHECK (ends_at > starts_at),
    CONSTRAINT captain_shifts_max_duration CHECK ((ends_at - starts_at) <= interval '16 hours')
);

CREATE INDEX captain_shifts_captain_state_idx
    ON fulfillment.captain_shifts (captain_person_id, state, starts_at DESC);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_shift_json(s fulfillment.captain_shifts) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', s.id,
        'captainId', s.captain_person_id,
        'startsAt', s.starts_at,
        'endsAt', s.ends_at,
        'state', s.state,
        'note', s.note,
        'createdBy', s.created_by,
        'revision', s.revision,
        'createdAt', s.created_at,
        'updatedAt', s.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_shift_json(s fulfillment.captain_shifts) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.schedule_captain_shift(subject uuid, p_captain_id bigint, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_note text DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    norm_note text := nullif(btrim(coalesce(p_note, '')), '');
    c fulfillment.captains%ROWTYPE;
    s fulfillment.captain_shifts%ROWTYPE;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_captain_id IS NULL OR p_captain_id < 1
       OR p_starts_at IS NULL OR p_ends_at IS NULL
       OR p_ends_at <= p_starts_at
       OR (p_ends_at - p_starts_at) > interval '16 hours'
       OR (norm_note IS NOT NULL AND (char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]')) THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO c
    FROM fulfillment.captains
    WHERE person_id = p_captain_id
    FOR SHARE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    IF NOT c.active THEN RETURN '409'::jsonb; END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_shifts:' || p_captain_id::text, 0));

    IF EXISTS (
        SELECT 1
        FROM fulfillment.captain_shifts ex
        WHERE ex.captain_person_id = p_captain_id
          AND ex.state IN ('scheduled', 'active')
          AND ex.starts_at < p_ends_at
          AND ex.ends_at > p_starts_at
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO fulfillment.captain_shifts (
        captain_person_id, starts_at, ends_at, state, note, created_by, revision, created_at, updated_at
    ) VALUES (
        p_captain_id, p_starts_at, p_ends_at, 'scheduled', norm_note, actor, 1, now_ts, now_ts
    )
    RETURNING * INTO s;

    RETURN fulfillment.captain_shift_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.schedule_captain_shift(subject uuid, p_captain_id bigint, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.schedule_captain_shift(subject uuid, p_captain_id bigint, p_starts_at timestamp with time zone, p_ends_at timestamp with time zone, p_note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_shifts(subject uuid, p_captain_id bigint DEFAULT NULL, p_limit integer DEFAULT 30) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    lim integer := greatest(1, least(coalesce(p_limit, 30), 100));
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.captain_shift_json(s) ORDER BY s.starts_at DESC, s.id DESC)
        FROM (
            SELECT * FROM fulfillment.captain_shifts
            WHERE (p_captain_id IS NULL OR captain_person_id = p_captain_id)
            ORDER BY starts_at DESC, id DESC
            LIMIT lim
        ) s
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_captain_shifts(subject uuid, p_captain_id bigint, p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_captain_shifts(subject uuid, p_captain_id bigint, p_limit integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_my_captain_shifts(subject uuid, p_limit integer DEFAULT 20) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    lim integer := greatest(1, least(coalesce(p_limit, 20), 100));
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.captain_shift_json(s) ORDER BY s.starts_at DESC, s.id DESC)
        FROM (
            SELECT * FROM fulfillment.captain_shifts
            WHERE captain_person_id = actor
            ORDER BY starts_at DESC, id DESC
            LIMIT lim
        ) s
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_my_captain_shifts(subject uuid, p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_my_captain_shifts(subject uuid, p_limit integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition_captain_shift(subject uuid, p_shift_id bigint, p_expected_revision integer, p_action text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    is_op boolean := false;
    now_ts timestamp with time zone := clock_timestamp();
    s fulfillment.captain_shifts%ROWTYPE;
    c fulfillment.captains%ROWTYPE;
    next_state text;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    SELECT EXISTS (
        SELECT 1 FROM operators.operators o
        WHERE o.person_id = actor AND o.state = 'active'
    ) INTO is_op;

    IF p_shift_id IS NULL OR p_shift_id < 1
       OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR p_action NOT IN ('start', 'complete', 'cancel') THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO s
    FROM fulfillment.captain_shifts
    WHERE id = p_shift_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF NOT is_op AND s.captain_person_id <> actor THEN
        RETURN '403'::jsonb;
    END IF;

    IF s.revision <> p_expected_revision THEN
        RETURN '409'::jsonb;
    END IF;

    IF p_action = 'start' THEN
        IF s.state <> 'scheduled' THEN RETURN '409'::jsonb; END IF;
        SELECT * INTO c FROM fulfillment.captains WHERE person_id = s.captain_person_id FOR UPDATE;
        IF NOT FOUND OR NOT c.active THEN RETURN '409'::jsonb; END IF;
        next_state := 'active';
        UPDATE fulfillment.captains
        SET available_until = greatest(coalesce(available_until, now_ts), s.ends_at),
            availability_revision = availability_revision + 1
        WHERE person_id = s.captain_person_id;
    ELSIF p_action = 'complete' THEN
        IF s.state <> 'active' THEN RETURN '409'::jsonb; END IF;
        next_state := 'completed';
    ELSE
        IF s.state NOT IN ('scheduled', 'active') THEN RETURN '409'::jsonb; END IF;
        next_state := 'cancelled';
    END IF;

    UPDATE fulfillment.captain_shifts
    SET state = next_state,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = s.id
    RETURNING * INTO s;

    RETURN fulfillment.captain_shift_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.transition_captain_shift(subject uuid, p_shift_id bigint, p_expected_revision integer, p_action text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.transition_captain_shift(subject uuid, p_shift_id bigint, p_expected_revision integer, p_action text) TO scope_runtime;
