-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_list_parcels() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(logistics.parcel_json(p) ORDER BY p.id DESC), '[]'::jsonb)
    FROM logistics.parcel_requests p;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_list_parcels() FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_list_parcels() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_resolve_parcel_exception(target_id bigint, expected_revision bigint, next_status text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision OR existing.status <> 'exception' THEN
        RAISE EXCEPTION 'parcel revision or exception status conflict' USING ERRCODE = '40001';
    END IF;
    PERFORM fulfillment.finish_vehicle_assignment('parcel', target_id, existing.reservation_id, next_status);
    UPDATE logistics.parcel_requests
    SET status = next_status, operator_note = norm_note,
        revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_resolve_parcel_exception(target_id bigint, expected_revision bigint, next_status text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_resolve_parcel_exception(target_id bigint, expected_revision bigint, next_status text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_update_parcel(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    existing logistics.parcel_requests;
    norm_currency text := nullif(upper(btrim(q_currency)), '');
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    IF next_status IS NULL OR next_status NOT IN ('quoted', 'cancelled') THEN
        RAISE EXCEPTION 'invalid operator parcel action' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]'
       OR (q_minor IS NULL) <> (norm_currency IS NULL)
       OR (q_minor IS NOT NULL AND (q_minor < 0 OR norm_currency !~ '^[A-Z]{3}$'))
       OR (next_status = 'quoted' AND q_minor IS NULL) THEN
        RAISE EXCEPTION 'invalid parcel quote or note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision
       OR existing.status NOT IN ('requested', 'quoted') OR existing.captain_person_id IS NOT NULL THEN
        RAISE EXCEPTION 'parcel revision or custody conflict' USING ERRCODE = '40001';
    END IF;
    IF next_status = 'cancelled' AND q_minor IS NOT NULL
       AND (q_minor IS DISTINCT FROM existing.quote_minor OR norm_currency IS DISTINCT FROM existing.quote_currency) THEN
        RAISE EXCEPTION 'cancellation cannot change quote' USING ERRCODE = '22023';
    END IF;
    IF next_status = 'quoted' THEN
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id);
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'parcel service area unavailable' USING ERRCODE = '40001';
        END;
    END IF;
    UPDATE logistics.parcel_requests
    SET status = next_status,
        quote_minor = CASE WHEN next_status = 'quoted' THEN q_minor ELSE existing.quote_minor END,
        quote_expires_at = NULL,
        quote_currency = CASE WHEN next_status = 'quoted' THEN norm_currency ELSE existing.quote_currency END,
        operator_note = norm_note, quote_approved_revision = NULL, revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_update_parcel(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_update_parcel(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; p logistics.parcel_requests;
BEGIN
 IF expires_at IS NOT NULL AND (next_status<>'quoted' OR expires_at<=clock_timestamp()) THEN
  RAISE EXCEPTION 'invalid quote deadline' USING ERRCODE='22023';
 END IF;
 result:=logistics.operator_update_parcel(target_id,expected_revision,next_status,q_minor,q_currency,note);
 IF result IS NULL THEN RETURN NULL; END IF;
 IF next_status='quoted' AND expires_at IS NOT NULL THEN
  IF expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'quote deadline passed' USING ERRCODE='22023'; END IF;
  UPDATE logistics.parcel_requests SET quote_expires_at=expires_at WHERE id=target_id RETURNING * INTO p;
  RETURN logistics.parcel_json(p);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone) TO scope_runtime;
