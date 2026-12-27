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
