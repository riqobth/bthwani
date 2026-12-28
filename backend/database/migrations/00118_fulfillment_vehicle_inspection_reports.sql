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
CREATE FUNCTION fulfillment.inspection_report_json(r fulfillment.vehicle_inspection_reports) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id, 'captainPersonId', r.captain_person_id, 'vehicleId', r.vehicle_id, 'requestId', r.request_id,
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
CREATE FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, p_vehicle_id bigint, expected_vehicle_revision bigint, finding text, observation text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    v fulfillment.registered_vehicles;
    existing fulfillment.vehicle_inspection_reports;
    normalized text := btrim(coalesce(observation, ''));
BEGIN
    IF request IS NULL OR request = '00000000-0000-0000-0000-000000000000'::uuid OR p_vehicle_id IS NULL OR p_vehicle_id < 1 OR expected_vehicle_revision IS NULL OR expected_vehicle_revision < 1
       OR finding IS NULL OR finding NOT IN ('none', 'reported')
       OR char_length(normalized) > 500 OR normalized ~ '[[:cntrl:]]'
       OR (finding = 'reported' AND normalized = '') THEN
        RAISE EXCEPTION 'invalid inspection' USING ERRCODE = '22023';
    END IF;
    SELECT c.person_id INTO cap_id FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject FOR SHARE OF c;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id AND captain_person_id = cap_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO existing FROM fulfillment.vehicle_inspection_reports
    WHERE captain_person_id = cap_id AND request_id = request;
    IF FOUND THEN
        IF existing.vehicle_id IS DISTINCT FROM p_vehicle_id
           OR existing.vehicle_revision IS DISTINCT FROM expected_vehicle_revision
           OR existing.findings IS DISTINCT FROM finding OR existing.notes IS DISTINCT FROM normalized THEN
            RAISE EXCEPTION 'inspection request conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.inspection_report_json(existing);
    END IF;
    IF v.revision <> expected_vehicle_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.vehicle_inspection_reports
        (captain_person_id, vehicle_id, request_id, vehicle_revision, vehicle_type, plate_number, make_model, findings, notes)
    VALUES (cap_id, v.id, request, v.revision, v.vehicle_type, v.plate_number, v.make_model, finding, normalized)
    RETURNING * INTO existing;
    RETURN fulfillment.inspection_report_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, p_vehicle_id bigint, expected_vehicle_revision bigint, finding text, observation text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, p_vehicle_id bigint, expected_vehicle_revision bigint, finding text, observation text) TO scope_runtime;
