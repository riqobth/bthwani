-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.activate_vehicle_assignment(subject uuid, request_id uuid, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    gate fulfillment.vehicle_assignment_activation;
    intent jsonb;
    replay jsonb;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'operator');
    IF actor IS NULL THEN RAISE EXCEPTION 'assignment operator grant required' USING ERRCODE = '42501'; END IF;
    IF expected_revision IS NULL OR expected_revision < 1 THEN
        RAISE EXCEPTION 'invalid expected revision' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('revision', expected_revision);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'activate_assignment', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    -- Exclusive lock on activation gate serializes against all new assignments.
    SELECT * INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR UPDATE;
    IF gate.revision <> expected_revision THEN
        RAISE EXCEPTION 'activation revision conflict' USING ERRCODE = '40001';
    END IF;
    IF gate.active THEN
        result := jsonb_build_object('active', gate.active, 'revision', gate.revision);
        INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
        VALUES (actor, request_id, 'activate_assignment', intent, result);
        RETURN result;
    END IF;

    -- Require all three service policies to be published before activation.
    IF EXISTS (SELECT 1 FROM fulfillment.vehicle_service_policy_heads WHERE service IN ('store','ride','parcel') AND version = 0) THEN
        RAISE EXCEPTION 'all service policies must be published before activation' USING ERRCODE = '40001';
    END IF;

    -- Inventory active legacy tasks without taking task locks.
    INSERT INTO fulfillment.legacy_active_task_inventory(kind, task_id, captain_person_id)
    SELECT 'store', d.order_id, d.captain_id
    FROM fulfillment.deliveries d
    WHERE d.captain_id IS NOT NULL AND d.stage IN ('assigned', 'authorized', 'picked_up') AND d.reservation_id IS NULL
    ON CONFLICT (kind, task_id) DO NOTHING;

    INSERT INTO fulfillment.legacy_active_task_inventory(kind, task_id, captain_person_id)
    SELECT 'ride', r.id, r.captain_person_id
    FROM mobility.rides r
    WHERE r.captain_person_id IS NOT NULL AND r.status IN ('assigned', 'arrived', 'in_progress') AND r.reservation_id IS NULL
    ON CONFLICT (kind, task_id) DO NOTHING;

    INSERT INTO fulfillment.legacy_active_task_inventory(kind, task_id, captain_person_id)
    SELECT 'parcel', p.id, p.captain_person_id
    FROM logistics.parcel_requests p
    WHERE p.captain_person_id IS NOT NULL AND p.status IN ('accepted', 'in_transit', 'exception') AND p.reservation_id IS NULL
    ON CONFLICT (kind, task_id) DO NOTHING;

    UPDATE fulfillment.vehicle_assignment_activation
    SET active = true,
        revision = revision + 1,
        activated_by = actor,
        activated_at = clock_timestamp()
    WHERE id = 1
    RETURNING * INTO gate;

    result := jsonb_build_object('active', gate.active, 'revision', gate.revision);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'activate_assignment', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.activate_vehicle_assignment(subject uuid, request_id uuid, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.activate_vehicle_assignment(subject uuid, request_id uuid, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.claim_with_vehicle(subject uuid, target_order bigint, expected bigint, vehicle_id bigint, selection_revision bigint, identity_revision bigint) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT fulfillment.transition_with_vehicle(subject, target_order, expected, 'claim', NULL,
        vehicle_id, selection_revision, identity_revision);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.claim_with_vehicle(subject uuid, target_order bigint, expected bigint, vehicle_id bigint, selection_revision bigint, identity_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.claim_with_vehicle(subject uuid, target_order bigint, expected bigint, vehicle_id bigint, selection_revision bigint, identity_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.reserve_vehicle_assignment(task_kind text, p_task_id bigint, p_claim_revision bigint, p_captain bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint, p_ride_class text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    existing fulfillment.vehicle_assignment_reservations;
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
    pol_ver bigint;
    created fulfillment.vehicle_assignment_reservations;
BEGIN
    IF task_kind NOT IN ('store', 'ride', 'parcel', 'shopping') OR p_task_id IS NULL OR p_task_id < 1
       OR p_claim_revision IS NULL OR p_claim_revision < 1 OR p_captain IS NULL OR p_captain < 1
       OR p_vehicle_id IS NULL OR p_vehicle_id < 1 OR p_selection_revision IS NULL OR p_selection_revision < 1
       OR p_identity_revision IS NULL OR p_identity_revision < 1 THEN
        RAISE EXCEPTION 'invalid vehicle assignment binding' USING ERRCODE = '22023';
    END IF;

    -- Idempotent replay for identical task/claim revision/binding.
    SELECT * INTO existing FROM fulfillment.vehicle_assignment_reservations
    WHERE kind = task_kind AND task_id = p_task_id AND claim_revision = p_claim_revision;
    IF FOUND THEN
        IF (existing.captain_person_id, existing.vehicle_id, existing.selection_revision, existing.identity_revision)
           IS DISTINCT FROM (p_captain, p_vehicle_id, p_selection_revision, p_identity_revision) THEN
            RAISE EXCEPTION 'conflicting reservation binding' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object(
            'reservationId', existing.id,
            'vehicleId', existing.vehicle_id,
            'selectionRevision', existing.selection_revision,
            'identityRevision', existing.identity_revision,
            'policyVersion', existing.policy_version
        );
    END IF;

    -- Block new assignment if Captain has any unresolved legacy active task from cutover inventory.
    IF EXISTS (
        SELECT 1 FROM fulfillment.legacy_active_task_inventory li
        WHERE li.captain_person_id = p_captain AND li.resolved_at IS NULL
    ) THEN
        RAISE EXCEPTION 'captain has unresolved legacy active task' USING ERRCODE = '40001';
    END IF;

    -- Shared registry lock (legacy vehicle row lock must already be held by caller).
    PERFORM pg_advisory_xact_lock_shared(81312, 1);

    SELECT * INTO sel FROM fulfillment.vehicle_registry_selections
    WHERE captain_person_id = p_captain;
    IF NOT FOUND OR sel.vehicle_id IS DISTINCT FROM p_vehicle_id OR sel.revision IS DISTINCT FROM p_selection_revision THEN
        RAISE EXCEPTION 'vehicle selection changed' USING ERRCODE = '40001';
    END IF;

    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id;
    IF NOT FOUND OR v.captain_person_id <> p_captain OR v.verification_state <> 'verified'
       OR v.identity_revision IS DISTINCT FROM p_identity_revision THEN
        RAISE EXCEPTION 'vehicle not eligible or identity changed' USING ERRCODE = '40001';
    END IF;

    IF EXISTS (
        SELECT 1 FROM fulfillment.registered_vehicle_holds h
        WHERE h.vehicle_id = p_vehicle_id AND h.released_at IS NULL
    ) THEN
        RAISE EXCEPTION 'vehicle is under safety hold' USING ERRCODE = '40001';
    END IF;

    IF EXISTS (
        SELECT 1 FROM fulfillment.vehicle_safety_holds h
        WHERE h.captain_person_id = p_captain AND h.released_at IS NULL
    ) THEN
        RAISE EXCEPTION 'captain has legacy safety hold' USING ERRCODE = '40001';
    END IF;

    pol_ver := fulfillment.check_vehicle_assignment_policy(task_kind, v, p_ride_class);

    INSERT INTO fulfillment.vehicle_assignment_reservations(
        kind, task_id, claim_revision, captain_person_id, vehicle_id,
        selection_revision, identity_revision, policy_version
    ) VALUES (
        task_kind, p_task_id, p_claim_revision, p_captain, p_vehicle_id,
        p_selection_revision, p_identity_revision, pol_ver
    ) RETURNING * INTO created;

    RETURN jsonb_build_object(
        'reservationId', created.id,
        'vehicleId', created.vehicle_id,
        'selectionRevision', created.selection_revision,
        'identityRevision', created.identity_revision,
        'policyVersion', created.policy_version
    );
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'vehicle assignment already reserved' USING ERRCODE = '40001';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.reserve_vehicle_assignment(task_kind text, p_task_id bigint, p_claim_revision bigint, p_captain bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint, p_ride_class text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.select_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_selection_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles; current_revision bigint;
BEGIN
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF vehicle_id IS NULL OR vehicle_id NOT BETWEEN 1 AND 9007199254740991
 OR expected_selection_revision IS NULL OR expected_selection_revision NOT BETWEEN 0 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid vehicle selection' USING ERRCODE='22023';
 END IF;
 intent:=jsonb_build_array('select',vehicle_id,expected_selection_revision);
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles r WHERE r.id=select_registered_vehicle.vehicle_id AND r.captain_person_id=actor;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.verification_state<>'verified' THEN RAISE EXCEPTION 'vehicle identity not verified' USING ERRCODE='40001'; END IF;
 SELECT s.revision INTO current_revision FROM fulfillment.vehicle_registry_selections s WHERE s.captain_person_id=actor;
 current_revision:=coalesce(current_revision,0);
 IF current_revision<>expected_selection_revision THEN RAISE EXCEPTION 'selection revision conflict' USING ERRCODE='40001'; END IF;
 INSERT INTO fulfillment.vehicle_registry_selections(captain_person_id,vehicle_id,revision)
 VALUES(actor,vehicle_id,current_revision+1)
 ON CONFLICT(captain_person_id) DO UPDATE SET vehicle_id=EXCLUDED.vehicle_id,revision=EXCLUDED.revision,updated_at=clock_timestamp();
 result:=jsonb_build_object('vehicleId',vehicle_id,'revision',current_revision+1);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.select_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_selection_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.select_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_selection_revision bigint) TO scope_runtime;
