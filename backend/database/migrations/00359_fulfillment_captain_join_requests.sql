-- +goose Up
-- Public Captain joining interest requests reviewed under Operator Operations.
-- Submitting an interest request never creates an account, grants the Captain role,
-- or authorizes dispatch.

CREATE TABLE fulfillment.captain_join_requests (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE,
    full_name text NOT NULL CHECK (
        char_length(full_name) BETWEEN 2 AND 120
        AND full_name = btrim(full_name)
        AND full_name !~ '[[:cntrl:]]'
    ),
    phone text NOT NULL CHECK (
        char_length(phone) BETWEEN 6 AND 32
        AND phone = btrim(phone)
        AND phone !~ '[[:cntrl:]]'
    ),
    city text NOT NULL CHECK (
        char_length(city) BETWEEN 2 AND 80
        AND city = btrim(city)
        AND city !~ '[[:cntrl:]]'
    ),
    vehicle_type text NOT NULL CHECK (
        vehicle_type IN ('motorcycle', 'car', 'van', 'bicycle', 'other')
    ),
    experience_note text CHECK (
        experience_note IS NULL OR (
            char_length(experience_note) BETWEEN 1 AND 500
            AND experience_note = btrim(experience_note)
            AND experience_note !~ '[[:cntrl:]]'
        )
    ),
    purpose_acknowledged boolean NOT NULL CHECK (purpose_acknowledged = true),
    status text NOT NULL DEFAULT 'new' CHECK (
        status IN ('new', 'contacted', 'eligible_for_onboarding', 'rejected', 'archived')
    ),
    revision integer NOT NULL DEFAULT 1 CHECK (revision >= 1),
    decided_by_person_id bigint REFERENCES identity.people(id),
    decided_at timestamp with time zone,
    decision_note text CHECK (
        decision_note IS NULL OR (
            char_length(decision_note) BETWEEN 1 AND 500
            AND decision_note = btrim(decision_note)
            AND decision_note !~ '[[:cntrl:]]'
        )
    ),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT captain_join_requests_decision_consistency CHECK (
        (status IN ('eligible_for_onboarding', 'rejected', 'archived') AND decided_by_person_id IS NOT NULL AND decided_at IS NOT NULL)
        OR (status IN ('new', 'contacted'))
    )
);

CREATE INDEX captain_join_requests_status_created_idx
    ON fulfillment.captain_join_requests (status, created_at DESC, id DESC);

CREATE TABLE fulfillment.captain_join_contact_attempts (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    join_request_id bigint NOT NULL REFERENCES fulfillment.captain_join_requests(id) ON DELETE CASCADE,
    operator_person_id bigint NOT NULL REFERENCES identity.people(id),
    channel text NOT NULL CHECK (channel IN ('phone', 'whatsapp', 'sms')),
    outcome text NOT NULL CHECK (outcome IN ('answered', 'no_answer', 'invalid_number', 'callback_requested')),
    note text CHECK (
        note IS NULL OR (
            char_length(note) BETWEEN 1 AND 300
            AND note = btrim(note)
            AND note !~ '[[:cntrl:]]'
        )
    ),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX captain_join_contact_attempts_request_idx
    ON fulfillment.captain_join_contact_attempts (join_request_id, created_at DESC, id DESC);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_join_request_json(r fulfillment.captain_join_requests) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'fullName', r.full_name,
        'phone', r.phone,
        'city', r.city,
        'vehicleType', r.vehicle_type,
        'experienceNote', r.experience_note,
        'purposeAcknowledged', r.purpose_acknowledged,
        'status', r.status,
        'revision', r.revision,
        'decidedByPersonId', r.decided_by_person_id,
        'decidedAt', r.decided_at,
        'decisionNote', r.decision_note,
        'createdAt', r.created_at,
        'updatedAt', r.updated_at,
        'contactAttempts', coalesce((
            SELECT jsonb_agg(
                jsonb_build_object(
                    'id', a.id,
                    'operatorPersonId', a.operator_person_id,
                    'channel', a.channel,
                    'outcome', a.outcome,
                    'note', a.note,
                    'createdAt', a.created_at
                )
                ORDER BY a.created_at DESC, a.id DESC
            )
            FROM fulfillment.captain_join_contact_attempts a
            WHERE a.join_request_id = r.id
        ), '[]'::jsonb)
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_join_request_json(r fulfillment.captain_join_requests) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.submit_captain_join_request(p_request_id uuid, p_full_name text, p_phone text, p_city text, p_vehicle_type text, p_experience_note text, p_purpose_acknowledged boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    v_name text := btrim(coalesce(p_full_name, ''));
    v_phone text := btrim(coalesce(p_phone, ''));
    v_city text := btrim(coalesce(p_city, ''));
    v_note text := NULLIF(btrim(coalesce(p_experience_note, '')), '');
    existing fulfillment.captain_join_requests%ROWTYPE;
    created fulfillment.captain_join_requests%ROWTYPE;
BEGIN
    IF p_request_id IS NULL
       OR p_purpose_acknowledged IS DISTINCT FROM true
       OR char_length(v_name) NOT BETWEEN 2 AND 120
       OR v_name ~ '[[:cntrl:]]'
       OR char_length(v_phone) NOT BETWEEN 6 AND 32
       OR v_phone ~ '[[:cntrl:]]'
       OR char_length(v_city) NOT BETWEEN 2 AND 80
       OR v_city ~ '[[:cntrl:]]'
       OR p_vehicle_type IS NULL
       OR p_vehicle_type NOT IN ('motorcycle', 'car', 'van', 'bicycle', 'other')
       OR (v_note IS NOT NULL AND (char_length(v_note) > 500 OR v_note ~ '[[:cntrl:]]')) THEN
        RETURN '400'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_join_request:' || p_request_id::text, 0));

    SELECT * INTO existing
    FROM fulfillment.captain_join_requests
    WHERE request_id = p_request_id;
    IF FOUND THEN
        IF existing.full_name = v_name
           AND existing.phone = v_phone
           AND existing.city = v_city
           AND existing.vehicle_type = p_vehicle_type
           AND existing.experience_note IS NOT DISTINCT FROM v_note
           AND existing.purpose_acknowledged = p_purpose_acknowledged THEN
            RETURN jsonb_build_object(
                'id', existing.id,
                'status', existing.status,
                'createdAt', existing.created_at,
                'nextStep', 'awaiting_operations_review'
            );
        END IF;
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO fulfillment.captain_join_requests (
        request_id, full_name, phone, city, vehicle_type, experience_note, purpose_acknowledged
    ) VALUES (
        p_request_id, v_name, v_phone, v_city, p_vehicle_type, v_note, true
    )
    RETURNING * INTO created;

    RETURN jsonb_build_object(
        'id', created.id,
        'status', created.status,
        'createdAt', created.created_at,
        'nextStep', 'awaiting_operations_review'
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.submit_captain_join_request(p_request_id uuid, p_full_name text, p_phone text, p_city text, p_vehicle_type text, p_experience_note text, p_purpose_acknowledged boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.submit_captain_join_request(p_request_id uuid, p_full_name text, p_phone text, p_city text, p_vehicle_type text, p_experience_note text, p_purpose_acknowledged boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_join_requests(subject uuid, p_status text DEFAULT NULL, p_limit integer DEFAULT 50) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    lim integer := greatest(1, least(coalesce(p_limit, 50), 100));
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_status IS NOT NULL AND p_status NOT IN ('new', 'contacted', 'eligible_for_onboarding', 'rejected', 'archived') THEN
        RETURN '400'::jsonb;
    END IF;

    RETURN coalesce((
        SELECT jsonb_agg(
            fulfillment.captain_join_request_json(r)
            ORDER BY (r.status = 'new') DESC, r.created_at DESC, r.id DESC
        )
        FROM (
            SELECT * FROM fulfillment.captain_join_requests
            WHERE (p_status IS NULL OR status = p_status)
            ORDER BY (status = 'new') DESC, created_at DESC, id DESC
            LIMIT lim
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_captain_join_requests(subject uuid, p_status text, p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_captain_join_requests(subject uuid, p_status text, p_limit integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_captain_join_contact_attempt(subject uuid, p_join_request_id bigint, p_expected_revision integer, p_channel text, p_outcome text, p_note text DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v_note text := NULLIF(btrim(coalesce(p_note, '')), '');
    r fulfillment.captain_join_requests%ROWTYPE;
    now_ts timestamp with time zone := clock_timestamp();
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_join_request_id IS NULL OR p_join_request_id < 1
       OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR p_channel IS NULL OR p_channel NOT IN ('phone', 'whatsapp', 'sms')
       OR p_outcome IS NULL OR p_outcome NOT IN ('answered', 'no_answer', 'invalid_number', 'callback_requested')
       OR (v_note IS NOT NULL AND (char_length(v_note) > 300 OR v_note ~ '[[:cntrl:]]')) THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO r
    FROM fulfillment.captain_join_requests
    WHERE id = p_join_request_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF r.revision <> p_expected_revision THEN
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO fulfillment.captain_join_contact_attempts (
        join_request_id, operator_person_id, channel, outcome, note, created_at
    ) VALUES (
        r.id, actor, p_channel, p_outcome, v_note, now_ts
    );

    UPDATE fulfillment.captain_join_requests
    SET status = CASE WHEN status = 'new' THEN 'contacted' ELSE status END,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = r.id
    RETURNING * INTO r;

    RETURN fulfillment.captain_join_request_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.record_captain_join_contact_attempt(subject uuid, p_join_request_id bigint, p_expected_revision integer, p_channel text, p_outcome text, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.record_captain_join_contact_attempt(subject uuid, p_join_request_id bigint, p_expected_revision integer, p_channel text, p_outcome text, p_note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.decide_captain_join_request(subject uuid, p_join_request_id bigint, p_expected_revision integer, p_decision text, p_note text DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v_note text := NULLIF(btrim(coalesce(p_note, '')), '');
    r fulfillment.captain_join_requests%ROWTYPE;
    now_ts timestamp with time zone := clock_timestamp();
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_join_request_id IS NULL OR p_join_request_id < 1
       OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR p_decision IS NULL OR p_decision NOT IN ('eligible_for_onboarding', 'rejected', 'archived')
       OR (p_decision = 'rejected' AND v_note IS NULL)
       OR (v_note IS NOT NULL AND (char_length(v_note) > 500 OR v_note ~ '[[:cntrl:]]')) THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO r
    FROM fulfillment.captain_join_requests
    WHERE id = p_join_request_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF r.revision <> p_expected_revision THEN
        RETURN '409'::jsonb;
    END IF;

    UPDATE fulfillment.captain_join_requests
    SET status = p_decision,
        decided_by_person_id = actor,
        decided_at = now_ts,
        decision_note = v_note,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = r.id
    RETURNING * INTO r;

    RETURN fulfillment.captain_join_request_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.decide_captain_join_request(subject uuid, p_join_request_id bigint, p_expected_revision integer, p_decision text, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.decide_captain_join_request(subject uuid, p_join_request_id bigint, p_expected_revision integer, p_decision text, p_note text) TO scope_runtime;

-- +goose Down
DROP FUNCTION IF EXISTS fulfillment.decide_captain_join_request(uuid, bigint, integer, text, text);
DROP FUNCTION IF EXISTS fulfillment.record_captain_join_contact_attempt(uuid, bigint, integer, text, text, text);
DROP FUNCTION IF EXISTS fulfillment.list_captain_join_requests(uuid, text, integer);
DROP FUNCTION IF EXISTS fulfillment.submit_captain_join_request(uuid, text, text, text, text, text, boolean);
DROP FUNCTION IF EXISTS fulfillment.captain_join_request_json(fulfillment.captain_join_requests);
DROP TABLE IF EXISTS fulfillment.captain_join_contact_attempts;
DROP TABLE IF EXISTS fulfillment.captain_join_requests;
