-- +goose Up
CREATE TABLE fulfillment.vehicle_document_review_history (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captain_vehicles(captain_person_id),
    doc_type text NOT NULL CHECK (doc_type IN ('vehicle_registration', 'insurance')),
    previous_state text NOT NULL CHECK (previous_state IN ('pending', 'verified', 'rejected')),
    previous_note text NOT NULL,
    previous_revision bigint NOT NULL,
    vehicle_revision bigint NOT NULL,
    reason text NOT NULL CHECK (reason IN ('unbound_review', 'vehicle_changed')),
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON TABLE fulfillment.vehicle_document_review_history FROM PUBLIC, scope_runtime;
REVOKE ALL ON SEQUENCE fulfillment.vehicle_document_review_history_id_seq FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.invalidate_vehicle_document_reviews()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION fulfillment.invalidate_vehicle_document_reviews() FROM PUBLIC, scope_runtime;
CREATE TRIGGER invalidate_vehicle_document_reviews
AFTER UPDATE OF vehicle_type, plate_number, make_model ON fulfillment.captain_vehicles
FOR EACH ROW EXECUTE FUNCTION fulfillment.invalidate_vehicle_document_reviews();

-- Existing reviews were never bound to a vehicle identity.
INSERT INTO fulfillment.vehicle_document_review_history
    (captain_person_id, doc_type, previous_state, previous_note, previous_revision, vehicle_revision, reason)
SELECT d.captain_person_id, d.doc_type, d.verification_state, d.review_note, d.revision, v.revision, 'unbound_review'
FROM fulfillment.captain_vehicle_documents d
JOIN fulfillment.captain_vehicles v USING (captain_person_id)
WHERE d.doc_type IN ('vehicle_registration', 'insurance');

UPDATE fulfillment.captain_vehicle_documents
SET verification_state = 'pending', review_note = '', revision = revision + 1, updated_at = clock_timestamp()
WHERE doc_type IN ('vehicle_registration', 'insurance');

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.upsert_captain_vehicle_document(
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.operator_review_vehicle_document(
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

-- +goose Down
-- Forward recovery preserves review history.
