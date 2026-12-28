-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.submit_captain_assignment_document(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_doc_type text, p_doc_number text, p_expires_on date, p_expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    norm_num text := btrim(coalesce(p_doc_number, ''));
    intent jsonb;
    replay jsonb;
    v fulfillment.registered_vehicles;
    existing fulfillment.assignment_documents;
    saved fulfillment.assignment_documents;
    result jsonb;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, true);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF p_doc_type IS NULL OR p_doc_type NOT IN ('driver_license', 'vehicle_registration', 'insurance')
       OR char_length(norm_num) NOT BETWEEN 1 AND 64 OR norm_num ~ '[[:cntrl:]]'
       OR p_expected_revision IS NULL OR p_expected_revision < 0 THEN
        RAISE EXCEPTION 'invalid assignment document' USING ERRCODE = '22023';
    END IF;
    IF p_doc_type = 'driver_license' AND (p_vehicle_id IS NOT NULL OR p_identity_revision IS NOT NULL) THEN
        RAISE EXCEPTION 'driver license must not bind to a vehicle' USING ERRCODE = '22023';
    END IF;
    IF p_doc_type <> 'driver_license' AND (p_vehicle_id IS NULL OR p_identity_revision IS NULL) THEN
        RAISE EXCEPTION 'vehicle document must bind to a vehicle and identity revision' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object(
        'vehicleId', p_vehicle_id, 'identityRevision', p_identity_revision,
        'type', p_doc_type, 'number', norm_num, 'expiresOn', p_expires_on,
        'revision', p_expected_revision
    );
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || cap_id::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(cap_id, request_id, 'submit_document', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    IF p_vehicle_id IS NOT NULL THEN
        SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id;
        IF NOT FOUND OR v.captain_person_id <> cap_id THEN RETURN NULL; END IF;
        IF v.identity_revision <> p_identity_revision THEN
            RAISE EXCEPTION 'vehicle identity revision conflict' USING ERRCODE = '40001';
        END IF;
    END IF;

    SELECT * INTO existing FROM fulfillment.assignment_documents
    WHERE captain_person_id = cap_id
      AND doc_type = p_doc_type
      AND ((p_vehicle_id IS NULL AND vehicle_id IS NULL) OR vehicle_id = p_vehicle_id)
    ORDER BY id DESC LIMIT 1 FOR UPDATE;

    IF NOT FOUND THEN
        IF p_expected_revision <> 0 THEN
            RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
        END IF;
        INSERT INTO fulfillment.assignment_documents(
            captain_person_id, vehicle_id, identity_revision, doc_type, doc_number, expires_on
        ) VALUES (
            cap_id, p_vehicle_id, p_identity_revision, p_doc_type, norm_num, p_expires_on
        ) RETURNING * INTO saved;
    ELSE
        IF existing.revision <> p_expected_revision THEN
            RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
        END IF;
        UPDATE fulfillment.assignment_documents
        SET identity_revision = p_identity_revision,
            doc_number = norm_num,
            expires_on = p_expires_on,
            state = 'pending',
            review_note = NULL,
            reviewed_by = NULL,
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = existing.id
        RETURNING * INTO saved;
    END IF;

    result := fulfillment.assignment_document_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (cap_id, request_id, 'submit_document', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.submit_captain_assignment_document(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_doc_type text, p_doc_number text, p_expires_on date, p_expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.submit_captain_assignment_document(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_doc_type text, p_doc_number text, p_expires_on date, p_expected_revision bigint) TO scope_runtime;
