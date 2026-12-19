-- +goose Up
CREATE TABLE fulfillment.captain_vehicles (
    captain_person_id bigint PRIMARY KEY REFERENCES fulfillment.captains(person_id),
    vehicle_type text NOT NULL CHECK (vehicle_type IN ('bicycle', 'motorcycle', 'car', 'van')),
    plate_number text NOT NULL CHECK (plate_number = btrim(plate_number) AND char_length(plate_number) BETWEEN 1 AND 32 AND plate_number !~ '[[:cntrl:]]'),
    make_model text NOT NULL CHECK (make_model = btrim(make_model) AND char_length(make_model) BETWEEN 1 AND 80 AND make_model !~ '[[:cntrl:]]'),
    color text NOT NULL CHECK (color = btrim(color) AND char_length(color) BETWEEN 1 AND 40 AND color !~ '[[:cntrl:]]'),
    verification_state text NOT NULL DEFAULT 'pending' CHECK (verification_state IN ('pending', 'verified', 'rejected')),
    review_note text NOT NULL DEFAULT '' CHECK (char_length(review_note) <= 240),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON TABLE fulfillment.captain_vehicles FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_json(v fulfillment.captain_vehicles)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'captainPersonId', v.captain_person_id,
        'vehicleType', v.vehicle_type,
        'plateNumber', v.plate_number,
        'makeModel', v.make_model,
        'color', v.color,
        'verificationState', v.verification_state,
        'reviewNote', v.review_note,
        'revision', v.revision,
        'updatedAt', v.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_json(fulfillment.captain_vehicles) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    row_out fulfillment.captain_vehicles;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO row_out FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    RETURN fulfillment.vehicle_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_captain_vehicle(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.get_captain_vehicle(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.upsert_captain_vehicle(
    subject uuid,
    v_type text,
    v_plate text,
    v_model text,
    v_color text,
    expected_revision bigint
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    existing fulfillment.captain_vehicles;
    norm_plate text := btrim(coalesce(v_plate, ''));
    norm_model text := btrim(coalesce(v_model, ''));
    norm_color text := btrim(coalesce(v_color, ''));
    row_out fulfillment.captain_vehicles;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
        RAISE EXCEPTION 'invalid vehicle type' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_plate) NOT BETWEEN 1 AND 32 OR norm_plate ~ '[[:cntrl:]]'
       OR char_length(norm_model) NOT BETWEEN 1 AND 80 OR norm_model ~ '[[:cntrl:]]'
       OR char_length(norm_color) NOT BETWEEN 1 AND 40 OR norm_color ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid vehicle fields' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id FOR UPDATE;
    IF NOT FOUND THEN
        IF expected_revision IS NULL OR expected_revision <> 0 THEN
            RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
        END IF;
        INSERT INTO fulfillment.captain_vehicles (captain_person_id, vehicle_type, plate_number, make_model, color)
        VALUES (cap_id, v_type, norm_plate, norm_model, norm_color)
        RETURNING * INTO row_out;
        RETURN fulfillment.vehicle_json(row_out);
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicles
    SET vehicle_type = v_type,
        plate_number = norm_plate,
        make_model = norm_model,
        color = norm_color,
        verification_state = 'pending',
        review_note = '',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = cap_id
    RETURNING * INTO row_out;
    RETURN fulfillment.vehicle_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.upsert_captain_vehicle(uuid, text, text, text, text, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.upsert_captain_vehicle(uuid, text, text, text, text, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_list_vehicles()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT coalesce(jsonb_agg(
        fulfillment.vehicle_json(v) || jsonb_build_object('captainActive', c.active)
        ORDER BY (v.verification_state = 'pending') DESC, v.updated_at DESC, v.captain_person_id ASC
    ), '[]'::jsonb)
    FROM fulfillment.captain_vehicles v
    JOIN fulfillment.captains c ON c.person_id = v.captain_person_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_list_vehicles() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.operator_list_vehicles() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_review_vehicle(
    target_captain bigint,
    expected_revision bigint,
    next_state text,
    note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    norm_note text := btrim(coalesce(note, ''));
    existing fulfillment.captain_vehicles;
    cap_active boolean;
BEGIN
    IF next_state IS NULL OR next_state NOT IN ('verified', 'rejected') THEN
        RAISE EXCEPTION 'invalid verification state' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' OR (next_state = 'rejected' AND norm_note = '') THEN
        RAISE EXCEPTION 'invalid review note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM fulfillment.captain_vehicles WHERE captain_person_id = target_captain FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicles
    SET verification_state = next_state,
        review_note = norm_note,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = target_captain
    RETURNING * INTO existing;
    SELECT active INTO cap_active FROM fulfillment.captains WHERE person_id = target_captain;
    RETURN fulfillment.vehicle_json(existing) || jsonb_build_object('captainActive', cap_active);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_review_vehicle(bigint, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.operator_review_vehicle(bigint, bigint, text, text) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves fleet verification history.
