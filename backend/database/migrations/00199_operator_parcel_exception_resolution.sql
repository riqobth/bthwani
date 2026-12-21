-- +goose Up
-- Allow operators to close exception parcels as returned or cancelled while preserving audit fields.
-- +goose StatementBegin
CREATE FUNCTION logistics.operator_resolve_parcel_exception(
    target_id bigint,
    expected_revision bigint,
    next_status text,
    note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing logistics.parcel_requests;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    IF next_status IS NULL OR next_status NOT IN ('returned', 'cancelled') THEN
        RAISE EXCEPTION 'invalid operator parcel exception resolution' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid operator note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision OR existing.status <> 'exception' THEN
        RAISE EXCEPTION 'parcel revision or exception status conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE logistics.parcel_requests
    SET status = next_status,
        operator_note = norm_note,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_resolve_parcel_exception(bigint,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.operator_resolve_parcel_exception(bigint,bigint,text,text) TO scope_runtime;

-- +goose Down
-- Preserve exception resolution audit capability through forward recovery.
