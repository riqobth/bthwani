-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.legacy_vehicle_hold_binding_json(b fulfillment.legacy_vehicle_hold_bindings) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'legacyHoldId', b.legacy_hold_id,
        'vehicleId', b.vehicle_id,
        'identityRevision', b.identity_revision,
        'note', b.note,
        'reconciledAt', b.reconciled_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.legacy_vehicle_hold_binding_json(b fulfillment.legacy_vehicle_hold_bindings) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) RETURNS jsonb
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
    IF NOT EXISTS (
        SELECT 1 FROM fulfillment.registered_vehicles v WHERE v.id = p_vehicle_id AND v.captain_person_id = cap_id
    ) THEN RETURN NULL; END IF;
    SELECT coalesce(jsonb_agg(fulfillment.registered_vehicle_hold_json(item) ORDER BY id DESC) FILTER (WHERE rn <= 50), '[]'::jsonb),
           count(*) > 50
    INTO items, has_more
    FROM (
        SELECT h AS item, h.id, row_number() OVER (ORDER BY h.id DESC) AS rn
        FROM fulfillment.registered_vehicle_holds h
        WHERE h.vehicle_id = p_vehicle_id AND (before_id IS NULL OR h.id < before_id)
        ORDER BY h.id DESC LIMIT 51
    ) page;
    RETURN jsonb_build_object('items', items, 'more', has_more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_captain_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_captain_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_operator_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    items jsonb;
    has_more boolean;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'safety');
    IF actor IS NULL THEN RAISE EXCEPTION 'safety officer grant required' USING ERRCODE = '42501'; END IF;
    SELECT coalesce(jsonb_agg(fulfillment.registered_vehicle_hold_json(item) ORDER BY id DESC) FILTER (WHERE rn <= 50), '[]'::jsonb),
           count(*) > 50
    INTO items, has_more
    FROM (
        SELECT h AS item, h.id, row_number() OVER (ORDER BY h.id DESC) AS rn
        FROM fulfillment.registered_vehicle_holds h
        WHERE h.vehicle_id = p_vehicle_id AND (before_id IS NULL OR h.id < before_id)
        ORDER BY h.id DESC LIMIT 51
    ) page;
    RETURN jsonb_build_object('items', items, 'more', has_more);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_operator_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_operator_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.place_registered_vehicle_hold(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_reason text, p_return_conditions text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_reason text := btrim(coalesce(p_reason, ''));
    norm_cond text := btrim(coalesce(p_return_conditions, ''));
    intent jsonb;
    replay jsonb;
    v fulfillment.registered_vehicles;
    saved fulfillment.registered_vehicle_holds;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'safety');
    IF actor IS NULL THEN RAISE EXCEPTION 'safety officer grant required' USING ERRCODE = '42501'; END IF;
    IF p_vehicle_id IS NULL OR p_vehicle_id < 1 OR p_identity_revision IS NULL OR p_identity_revision < 1
       OR char_length(norm_reason) NOT BETWEEN 1 AND 500 OR norm_reason ~ '[[:cntrl:]]'
       OR char_length(norm_cond) NOT BETWEEN 1 AND 500 OR norm_cond ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid registered vehicle hold' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('vehicleId', p_vehicle_id, 'identityRevision', p_identity_revision, 'reason', norm_reason, 'returnConditions', norm_cond);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'place_vehicle_hold', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.identity_revision <> p_identity_revision THEN
        RAISE EXCEPTION 'vehicle identity revision conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.registered_vehicle_holds h WHERE h.vehicle_id = p_vehicle_id AND h.released_at IS NULL) THEN
        RAISE EXCEPTION 'active vehicle hold already exists' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.registered_vehicle_holds(
        vehicle_id, identity_revision, reason, return_conditions, placed_by
    ) VALUES (
        p_vehicle_id, p_identity_revision, norm_reason, norm_cond, actor
    ) RETURNING * INTO saved;

    result := fulfillment.registered_vehicle_hold_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'place_vehicle_hold', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.place_registered_vehicle_hold(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_reason text, p_return_conditions text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.place_registered_vehicle_hold(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_reason text, p_return_conditions text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.reconcile_legacy_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_vehicle_id bigint, p_identity_revision bigint, p_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_note text := btrim(coalesce(p_note, ''));
    intent jsonb;
    replay jsonb;
    lh fulfillment.vehicle_safety_holds;
    v fulfillment.registered_vehicles;
    saved fulfillment.legacy_vehicle_hold_bindings;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'safety');
    IF actor IS NULL THEN RAISE EXCEPTION 'safety officer grant required' USING ERRCODE = '42501'; END IF;
    IF p_hold_id IS NULL OR p_hold_id < 1 OR p_vehicle_id IS NULL OR p_vehicle_id < 1
       OR p_identity_revision IS NULL OR p_identity_revision < 1
       OR char_length(norm_note) NOT BETWEEN 1 AND 500 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid legacy hold reconciliation' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('holdId', p_hold_id, 'vehicleId', p_vehicle_id, 'identityRevision', p_identity_revision, 'note', norm_note);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'reconcile_legacy_hold', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    SELECT * INTO lh FROM fulfillment.vehicle_safety_holds WHERE id = p_hold_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.identity_revision <> p_identity_revision THEN
        RAISE EXCEPTION 'vehicle identity revision conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.legacy_vehicle_hold_bindings b WHERE b.legacy_hold_id = p_hold_id) THEN
        RAISE EXCEPTION 'legacy hold already reconciled' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.legacy_vehicle_hold_bindings(
        legacy_hold_id, vehicle_id, identity_revision, note, reconciled_by
    ) VALUES (
        p_hold_id, p_vehicle_id, p_identity_revision, norm_note, actor
    ) RETURNING * INTO saved;

    result := fulfillment.legacy_vehicle_hold_binding_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'reconcile_legacy_hold', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.reconcile_legacy_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_vehicle_id bigint, p_identity_revision bigint, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.reconcile_legacy_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_vehicle_id bigint, p_identity_revision bigint, p_note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.registered_vehicle_hold_json(h fulfillment.registered_vehicle_holds) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', h.id,
        'vehicleId', h.vehicle_id,
        'identityRevision', h.identity_revision,
        'revision', h.revision,
        'active', h.released_at IS NULL,
        'reason', h.reason,
        'returnConditions', h.return_conditions,
        'placedAt', h.placed_at,
        'releaseNote', h.release_note,
        'releasedAt', h.released_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.registered_vehicle_hold_json(h fulfillment.registered_vehicle_holds) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.release_registered_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_expected_revision bigint, p_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_note text := btrim(coalesce(p_note, ''));
    intent jsonb;
    replay jsonb;
    h fulfillment.registered_vehicle_holds;
    saved fulfillment.registered_vehicle_holds;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'safety');
    IF actor IS NULL THEN RAISE EXCEPTION 'safety officer grant required' USING ERRCODE = '42501'; END IF;
    IF p_hold_id IS NULL OR p_hold_id < 1 OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR char_length(norm_note) NOT BETWEEN 1 AND 500 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid hold release' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('holdId', p_hold_id, 'revision', p_expected_revision, 'note', norm_note);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'release_vehicle_hold', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    SELECT * INTO h FROM fulfillment.registered_vehicle_holds WHERE id = p_hold_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF h.revision <> p_expected_revision THEN
        RAISE EXCEPTION 'hold revision conflict' USING ERRCODE = '40001';
    END IF;
    IF h.released_at IS NOT NULL THEN
        RAISE EXCEPTION 'hold already released' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.registered_vehicle_holds
    SET revision = revision + 1,
        release_note = norm_note,
        released_by = actor,
        released_at = clock_timestamp()
    WHERE id = p_hold_id
    RETURNING * INTO saved;

    result := fulfillment.registered_vehicle_hold_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'release_vehicle_hold', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.release_registered_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_expected_revision bigint, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.release_registered_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_expected_revision bigint, p_note text) TO scope_runtime;
