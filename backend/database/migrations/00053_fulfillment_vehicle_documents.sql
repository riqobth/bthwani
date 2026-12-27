-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.assignment_document_json(d fulfillment.assignment_documents) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', d.id,
        'captainPersonId', d.captain_person_id,
        'vehicleId', d.vehicle_id,
        'identityRevision', d.identity_revision,
        'type', d.doc_type,
        'number', d.doc_number,
        'expiresOn', CASE WHEN d.expires_on IS NULL THEN NULL ELSE to_char(d.expires_on, 'YYYY-MM-DD') END,
        'state', d.state,
        'reviewNote', d.review_note,
        'revision', d.revision,
        'updatedAt', d.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.assignment_document_json(d fulfillment.assignment_documents) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.invalidate_vehicle_document_reviews() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF (OLD.vehicle_type, OLD.plate_number, OLD.make_model)
       IS DISTINCT FROM (NEW.vehicle_type, NEW.plate_number, NEW.make_model) THEN
        INSERT INTO fulfillment.vehicle_document_review_history
            (captain_person_id, doc_type, previous_state, previous_note, previous_revision, vehicle_revision, reason)
        SELECT d.captain_person_id, d.doc_type, d.verification_state, d.review_note, d.revision, OLD.revision, 'vehicle_changed'
        FROM fulfillment.captain_vehicle_documents d
        WHERE d.captain_person_id = NEW.captain_person_id AND d.doc_type IN ('vehicle_registration', 'insurance');

        UPDATE fulfillment.captain_vehicle_documents
        SET verification_state = 'pending', review_note = '', revision = revision + 1, updated_at = clock_timestamp()
        WHERE captain_person_id = NEW.captain_person_id AND doc_type IN ('vehicle_registration', 'insurance');
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.invalidate_vehicle_document_reviews() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_assignment_documents(subject uuid, p_vehicle_id bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    items jsonb;
    has_more boolean;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF p_vehicle_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM fulfillment.registered_vehicles v WHERE v.id = p_vehicle_id AND v.captain_person_id = cap_id
    ) THEN
        RETURN jsonb_build_object('items', '[]'::jsonb, 'more', false);
    END IF;
    SELECT coalesce(jsonb_agg(fulfillment.assignment_document_json(item) ORDER BY id DESC) FILTER (WHERE rn <= 50), '[]'::jsonb),
           count(*) > 50
    INTO items, has_more
    FROM (
        SELECT d AS item, d.id, row_number() OVER (ORDER BY d.id DESC) AS rn
        FROM fulfillment.assignment_documents d
        WHERE d.captain_person_id = cap_id
          AND (p_vehicle_id IS NULL OR d.vehicle_id = p_vehicle_id)
          AND (before_id IS NULL OR d.id < before_id)
        ORDER BY d.id DESC LIMIT 51
    ) page;
    RETURN jsonb_build_object('items', items, 'more', has_more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_captain_assignment_documents(subject uuid, p_vehicle_id bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_captain_assignment_documents(subject uuid, p_vehicle_id bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_vehicle_documents(subject uuid) RETURNS jsonb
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
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(
            fulfillment.vehicle_document_json(d)
            ORDER BY d.doc_type ASC
        )
        FROM fulfillment.captain_vehicle_documents d
        WHERE d.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_captain_vehicle_documents(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_captain_vehicle_documents(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_operator_assignment_documents(subject uuid, p_captain_id bigint, p_vehicle_id bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    items jsonb;
    has_more boolean;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'document_reviewer');
    IF actor IS NULL THEN RAISE EXCEPTION 'document reviewer grant required' USING ERRCODE = '42501'; END IF;
    SELECT coalesce(jsonb_agg(fulfillment.assignment_document_json(item) ORDER BY id DESC) FILTER (WHERE rn <= 50), '[]'::jsonb),
           count(*) > 50
    INTO items, has_more
    FROM (
        SELECT d AS item, d.id, row_number() OVER (ORDER BY d.id DESC) AS rn
        FROM fulfillment.assignment_documents d
        WHERE (p_captain_id IS NULL OR d.captain_person_id = p_captain_id)
          AND (p_vehicle_id IS NULL OR d.vehicle_id = p_vehicle_id)
          AND (before_id IS NULL OR d.id < before_id)
        ORDER BY d.id DESC LIMIT 51
    ) page;
    RETURN jsonb_build_object('items', items, 'more', has_more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_operator_assignment_documents(subject uuid, p_captain_id bigint, p_vehicle_id bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_operator_assignment_documents(subject uuid, p_captain_id bigint, p_vehicle_id bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_list_vehicle_documents() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(
        fulfillment.vehicle_document_json(d)
        ORDER BY (d.verification_state = 'pending') DESC,
                 (d.expires_on IS NULL) ASC,
                 d.expires_on ASC,
                 d.updated_at DESC,
                 d.captain_person_id ASC,
                 d.doc_type ASC
    ), '[]'::jsonb)
    FROM fulfillment.captain_vehicle_documents d;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_list_vehicle_documents() FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_list_vehicle_documents() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_review_vehicle_document(target_captain bigint, d_type text, expected_revision bigint, next_state text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    norm_note text := btrim(coalesce(note, ''));
    existing fulfillment.captain_vehicle_documents;
BEGIN
    IF d_type IS NULL OR d_type NOT IN ('driver_license', 'vehicle_registration', 'insurance') THEN
        RAISE EXCEPTION 'invalid document type' USING ERRCODE = '22023';
    END IF;
    IF next_state IS NULL OR next_state NOT IN ('verified', 'rejected') THEN
        RAISE EXCEPTION 'invalid verification state' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' OR (next_state = 'rejected' AND norm_note = '') THEN
        RAISE EXCEPTION 'invalid review note' USING ERRCODE = '22023';
    END IF;
    PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id = target_captain FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing
    FROM fulfillment.captain_vehicle_documents
    WHERE captain_person_id = target_captain AND doc_type = d_type
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision IS DISTINCT FROM expected_revision THEN
        RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicle_documents
    SET verification_state = next_state,
        review_note = norm_note,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = target_captain AND doc_type = d_type
    RETURNING * INTO existing;
    RETURN fulfillment.vehicle_document_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_review_vehicle_document(target_captain bigint, d_type text, expected_revision bigint, next_state text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_review_vehicle_document(target_captain bigint, d_type text, expected_revision bigint, next_state text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_document_contexts() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'document', fulfillment.vehicle_document_json(d),
        'vehicle', jsonb_build_object(
            'vehicleType', v.vehicle_type,
            'plateNumber', v.plate_number,
            'makeModel', v.make_model,
            'revision', v.revision
        )
    ) ORDER BY (d.verification_state = 'pending') DESC,
               (d.expires_on IS NULL) ASC, d.expires_on ASC,
               d.updated_at DESC, d.captain_person_id ASC, d.doc_type ASC), '[]'::jsonb)
    FROM fulfillment.captain_vehicle_documents d
    JOIN fulfillment.captain_vehicles v USING (captain_person_id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_document_contexts() FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_vehicle_document_contexts() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.review_assignment_document(subject uuid, request_id uuid, p_doc_id bigint, p_expected_revision bigint, p_decision text, p_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_note text := nullif(btrim(coalesce(p_note, '')), '');
    intent jsonb;
    replay jsonb;
    doc fulfillment.assignment_documents;
    saved fulfillment.assignment_documents;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'document_reviewer');
    IF actor IS NULL THEN RAISE EXCEPTION 'document reviewer grant required' USING ERRCODE = '42501'; END IF;
    IF p_decision IS NULL OR p_decision NOT IN ('verified', 'rejected') OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR (norm_note IS NOT NULL AND (char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]'))
       OR (p_decision = 'rejected' AND norm_note IS NULL) THEN
        RAISE EXCEPTION 'invalid document review' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('documentId', p_doc_id, 'revision', p_expected_revision, 'decision', p_decision, 'note', norm_note);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'review_document', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    SELECT * INTO doc FROM fulfillment.assignment_documents WHERE id = p_doc_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM fulfillment.assignment_documents newer
        WHERE newer.captain_person_id=doc.captain_person_id AND newer.doc_type=doc.doc_type
          AND newer.vehicle_id IS NOT DISTINCT FROM doc.vehicle_id AND newer.id>doc.id) THEN
        RAISE EXCEPTION 'document superseded' USING ERRCODE='40001';
    END IF;
    IF doc.revision <> p_expected_revision THEN
        RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.assignment_documents
    SET state = p_decision,
        review_note = norm_note,
        reviewed_by = actor,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = p_doc_id
    RETURNING * INTO saved;

    result := fulfillment.assignment_document_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'review_document', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.review_assignment_document(subject uuid, request_id uuid, p_doc_id bigint, p_expected_revision bigint, p_decision text, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.review_assignment_document(subject uuid, request_id uuid, p_doc_id bigint, p_expected_revision bigint, p_decision text, p_note text) TO scope_runtime;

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

-- +goose StatementBegin
CREATE FUNCTION fulfillment.upsert_captain_vehicle_document(subject uuid, d_type text, d_number text, d_expires date, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    existing fulfillment.captain_vehicle_documents;
    norm_number text := btrim(coalesce(d_number, ''));
    row_out fulfillment.captain_vehicle_documents;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'vehicle required before documents' USING ERRCODE = '22023';
    END IF;
    IF d_type IS NULL OR d_type NOT IN ('driver_license', 'vehicle_registration', 'insurance') THEN
        RAISE EXCEPTION 'invalid document type' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_number) NOT BETWEEN 1 AND 64 OR norm_number ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid document number' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing
    FROM fulfillment.captain_vehicle_documents
    WHERE captain_person_id = cap_id AND doc_type = d_type
    FOR UPDATE;
    IF NOT FOUND THEN
        IF expected_revision IS NULL OR expected_revision <> 0 THEN
            RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
        END IF;
        INSERT INTO fulfillment.captain_vehicle_documents (captain_person_id, doc_type, document_number, expires_on)
        VALUES (cap_id, d_type, norm_number, d_expires)
        RETURNING * INTO row_out;
        RETURN fulfillment.vehicle_document_json(row_out);
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicle_documents
    SET document_number = norm_number,
        expires_on = d_expires,
        verification_state = 'pending',
        review_note = '',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = cap_id AND doc_type = d_type
    RETURNING * INTO row_out;
    RETURN fulfillment.vehicle_document_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.upsert_captain_vehicle_document(subject uuid, d_type text, d_number text, d_expires date, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.upsert_captain_vehicle_document(subject uuid, d_type text, d_number text, d_expires date, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_document_json(d fulfillment.captain_vehicle_documents) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'captainPersonId', d.captain_person_id,
        'docType', d.doc_type,
        'documentNumber', d.document_number,
        'expiresOn', CASE WHEN d.expires_on IS NULL THEN NULL ELSE to_char(d.expires_on, 'YYYY-MM-DD') END,
        'verificationState', d.verification_state,
        'reviewNote', d.review_note,
        'revision', d.revision,
        'updatedAt', d.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_document_json(d fulfillment.captain_vehicle_documents) FROM PUBLIC;
