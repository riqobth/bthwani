-- +goose Up
CREATE TABLE fulfillment.captain_vehicle_documents (
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captain_vehicles(captain_person_id),
    doc_type text NOT NULL CHECK (doc_type IN ('driver_license', 'vehicle_registration', 'insurance')),
    document_number text NOT NULL CHECK (document_number = btrim(document_number) AND char_length(document_number) BETWEEN 1 AND 64 AND document_number !~ '[[:cntrl:]]'),
    expires_on date,
    verification_state text NOT NULL DEFAULT 'pending' CHECK (verification_state IN ('pending', 'verified', 'rejected')),
    review_note text NOT NULL DEFAULT '' CHECK (char_length(review_note) <= 240),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (captain_person_id, doc_type)
);
REVOKE ALL ON TABLE fulfillment.captain_vehicle_documents FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_document_json(d fulfillment.captain_vehicle_documents)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION fulfillment.vehicle_document_json(fulfillment.captain_vehicle_documents) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_vehicle_documents(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION fulfillment.list_captain_vehicle_documents(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.list_captain_vehicle_documents(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.upsert_captain_vehicle_document(
    subject uuid,
    d_type text,
    d_number text,
    d_expires date,
    expected_revision bigint
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
    IF NOT EXISTS (SELECT 1 FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id) THEN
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
REVOKE ALL ON FUNCTION fulfillment.upsert_captain_vehicle_document(uuid, text, text, date, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.upsert_captain_vehicle_document(uuid, text, text, date, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_list_vehicle_documents()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
GRANT EXECUTE ON FUNCTION fulfillment.operator_list_vehicle_documents() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_review_vehicle_document(
    target_captain bigint,
    d_type text,
    expected_revision bigint,
    next_state text,
    note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
    SELECT * INTO existing
    FROM fulfillment.captain_vehicle_documents
    WHERE captain_person_id = target_captain AND doc_type = d_type
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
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
REVOKE ALL ON FUNCTION fulfillment.operator_review_vehicle_document(bigint, text, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.operator_review_vehicle_document(bigint, text, bigint, text, text) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves fleet qualification history.
