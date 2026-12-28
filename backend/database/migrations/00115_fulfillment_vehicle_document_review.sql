-- +goose Up
SET LOCAL check_function_bodies = off;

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
