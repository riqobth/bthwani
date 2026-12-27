-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_vehicle_inspections(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE WHEN NOT EXISTS (
        SELECT 1 FROM identity.identity_links l JOIN fulfillment.captains c ON c.person_id = l.person_id
        WHERE l.provider_subject = subject
    ) THEN NULL ELSE coalesce((
        SELECT jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports) ORDER BY r.reported_at DESC, r.id DESC)
        FROM (
            SELECT i.* FROM fulfillment.vehicle_inspection_reports i
            JOIN identity.identity_links l ON l.person_id = i.captain_person_id
            WHERE l.provider_subject = subject ORDER BY i.reported_at DESC, i.id DESC LIMIT 50
        ) r
    ), '[]'::jsonb) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_vehicle_inspections(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_vehicle_inspections(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_vehicle_inspections_before(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    anchor timestamptz;
BEGIN
    SELECT c.person_id INTO cap_id FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id=l.person_id
    WHERE l.provider_subject=subject;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT reported_at INTO anchor FROM fulfillment.vehicle_inspection_reports
    WHERE id=before_id AND captain_person_id=cap_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports)
                         ORDER BY r.reported_at DESC, r.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_inspection_reports
            WHERE captain_person_id=cap_id AND (reported_at,id)<(anchor,before_id)
            ORDER BY reported_at DESC,id DESC LIMIT 50
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_vehicle_inspections_before(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_vehicle_inspections_before(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_vehicle_safety_holds(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.vehicle_safety_hold_json(h) ORDER BY (h.released_at IS NULL) DESC, h.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_safety_holds
            WHERE captain_person_id = cap_id
            ORDER BY (released_at IS NULL) DESC, id DESC
            LIMIT 100
        ) h
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_vehicle_safety_holds(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_vehicle_safety_holds(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.inspection_report_json(r fulfillment.vehicle_inspection_reports) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id, 'captainPersonId', r.captain_person_id, 'requestId', r.request_id,
        'vehicleRevision', r.vehicle_revision, 'vehicleType', r.vehicle_type,
        'plateNumber', r.plate_number, 'makeModel', r.make_model,
        'findings', r.findings, 'notes', r.notes, 'reportedAt', r.reported_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.inspection_report_json(r fulfillment.vehicle_inspection_reports) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_inspections() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports) ORDER BY r.reported_at DESC, r.id DESC), '[]'::jsonb)
    FROM (
        SELECT * FROM fulfillment.vehicle_inspection_reports ORDER BY reported_at DESC, id DESC LIMIT 100
    ) r;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_inspections() FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_vehicle_inspections() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_inspections_before(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE anchor timestamptz;
BEGIN
    IF NOT EXISTS (
        SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
        WHERE l.provider_subject=subject AND o.state='active'
    ) THEN RETURN NULL; END IF;
    SELECT reported_at INTO anchor FROM fulfillment.vehicle_inspection_reports WHERE id=before_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports)
                         ORDER BY r.reported_at DESC, r.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_inspection_reports
            WHERE (reported_at,id)<(anchor,before_id)
            ORDER BY reported_at DESC,id DESC LIMIT 100
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_inspections_before(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_vehicle_inspections_before(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_safety_holds(subject uuid, captain bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF fulfillment.maintenance_operator(subject) IS NULL THEN RETURN NULL; END IF;
    IF captain IS NOT NULL AND captain < 1 THEN
        RAISE EXCEPTION 'invalid captain id' USING ERRCODE = '22023';
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.vehicle_safety_hold_json(h) ORDER BY (h.released_at IS NULL) DESC, h.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_safety_holds
            WHERE captain IS NULL OR captain_person_id = captain
            ORDER BY (released_at IS NULL) DESC, id DESC
            LIMIT 100
        ) h
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_safety_holds(subject uuid, captain bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_vehicle_safety_holds(subject uuid, captain bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.place_vehicle_safety_hold(subject uuid, request_key uuid, captain bigint, expected_revision bigint, hold_reason text, conditions text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v fulfillment.captain_vehicles%ROWTYPE;
    h fulfillment.vehicle_safety_holds%ROWTYPE;
    norm_reason text := btrim(coalesce(hold_reason, ''));
    norm_conditions text := btrim(coalesce(conditions, ''));
BEGIN
    actor := fulfillment.maintenance_operator(subject);
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR captain IS NULL OR captain < 1
       OR expected_revision IS NULL OR expected_revision < 1
       OR char_length(norm_reason) NOT BETWEEN 1 AND 500 OR norm_reason ~ '[[:cntrl:]]'
       OR char_length(norm_conditions) NOT BETWEEN 1 AND 500 OR norm_conditions ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid safety hold' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.safety_hold.place:' || request_key::text, 0));
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE place_request_id = request_key;
    IF FOUND THEN
        IF (h.placed_by_operator_id, h.captain_person_id, h.placed_vehicle_revision, h.reason, h.return_conditions)
           IS DISTINCT FROM (actor, captain, expected_revision, norm_reason, norm_conditions) THEN
            RAISE EXCEPTION 'safety hold request conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.vehicle_safety_hold_json(h);
    END IF;
    SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id = captain FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.vehicle_safety_holds WHERE captain_person_id = captain AND released_at IS NULL) THEN
        RAISE EXCEPTION 'active safety hold exists' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.vehicle_safety_holds(
        captain_person_id, place_request_id, placed_by_operator_id, placed_vehicle_revision,
        vehicle_type, plate_number, make_model, reason, return_conditions
    ) VALUES (
        captain, request_key, actor, v.revision,
        v.vehicle_type, v.plate_number, v.make_model, norm_reason, norm_conditions
    ) RETURNING * INTO h;
    RETURN fulfillment.vehicle_safety_hold_json(h);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.place_vehicle_safety_hold(subject uuid, request_key uuid, captain bigint, expected_revision bigint, hold_reason text, conditions text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.place_vehicle_safety_hold(subject uuid, request_key uuid, captain bigint, expected_revision bigint, hold_reason text, conditions text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.release_vehicle_safety_hold(subject uuid, request_key uuid, hold_id bigint, expected_revision bigint, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v fulfillment.captain_vehicles%ROWTYPE;
    h fulfillment.vehicle_safety_holds%ROWTYPE;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    actor := fulfillment.maintenance_operator(subject);
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR hold_id IS NULL OR hold_id < 1
       OR expected_revision IS NULL OR expected_revision < 1
       OR char_length(norm_note) NOT BETWEEN 1 AND 500 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid safety hold release' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.safety_hold.release:' || request_key::text, 0));
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE release_request_id = request_key;
    IF FOUND THEN
        IF (h.id, h.released_by_operator_id, h.released_vehicle_revision, h.release_note)
           IS DISTINCT FROM (hold_id, actor, expected_revision, norm_note) THEN
            RAISE EXCEPTION 'safety hold release conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.vehicle_safety_hold_json(h);
    END IF;
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE id = hold_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id = h.captain_person_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE id = hold_id FOR UPDATE;
    IF h.released_at IS NOT NULL THEN
        RAISE EXCEPTION 'safety hold already released' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.vehicle_safety_holds
    SET release_request_id = request_key,
        released_by_operator_id = actor,
        released_vehicle_revision = v.revision,
        release_note = norm_note,
        released_at = clock_timestamp()
    WHERE id = hold_id
    RETURNING * INTO h;
    RETURN fulfillment.vehicle_safety_hold_json(h);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.release_vehicle_safety_hold(subject uuid, request_key uuid, hold_id bigint, expected_revision bigint, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.release_vehicle_safety_hold(subject uuid, request_key uuid, hold_id bigint, expected_revision bigint, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, expected_vehicle_revision bigint, finding text, observation text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    v fulfillment.captain_vehicles;
    existing fulfillment.vehicle_inspection_reports;
    normalized text := btrim(coalesce(observation, ''));
BEGIN
    IF request IS NULL OR request = '00000000-0000-0000-0000-000000000000'::uuid OR expected_vehicle_revision IS NULL OR expected_vehicle_revision < 1
       OR finding IS NULL OR finding NOT IN ('none', 'reported')
       OR char_length(normalized) > 500 OR normalized ~ '[[:cntrl:]]'
       OR (finding = 'reported' AND normalized = '') THEN
        RAISE EXCEPTION 'invalid inspection' USING ERRCODE = '22023';
    END IF;
    SELECT c.person_id INTO cap_id FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject FOR SHARE OF c;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO existing FROM fulfillment.vehicle_inspection_reports
    WHERE captain_person_id = cap_id AND request_id = request;
    IF FOUND THEN
        IF existing.vehicle_revision IS DISTINCT FROM expected_vehicle_revision
           OR existing.findings IS DISTINCT FROM finding OR existing.notes IS DISTINCT FROM normalized THEN
            RAISE EXCEPTION 'inspection request conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.inspection_report_json(existing);
    END IF;
    IF v.revision <> expected_vehicle_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.vehicle_inspection_reports
        (captain_person_id, request_id, vehicle_revision, vehicle_type, plate_number, make_model, findings, notes)
    VALUES (cap_id, request, v.revision, v.vehicle_type, v.plate_number, v.make_model, finding, normalized)
    RETURNING * INTO existing;
    RETURN fulfillment.inspection_report_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, expected_vehicle_revision bigint, finding text, observation text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, expected_vehicle_revision bigint, finding text, observation text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_safety_hold_json(h fulfillment.vehicle_safety_holds) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', h.id,
        'captainPersonId', h.captain_person_id,
        'active', h.released_at IS NULL,
        'placeRequestId', h.place_request_id,
        'placedByOperatorId', h.placed_by_operator_id,
        'placedVehicleRevision', h.placed_vehicle_revision,
        'vehicleType', h.vehicle_type,
        'plateNumber', h.plate_number,
        'makeModel', h.make_model,
        'reason', h.reason,
        'returnConditions', h.return_conditions,
        'placedAt', h.placed_at,
        'releaseRequestId', h.release_request_id,
        'releasedByOperatorId', h.released_by_operator_id,
        'releasedVehicleRevision', h.released_vehicle_revision,
        'releaseNote', h.release_note,
        'releasedAt', h.released_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_safety_hold_json(h fulfillment.vehicle_safety_holds) FROM PUBLIC;
