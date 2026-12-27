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
CREATE FUNCTION fulfillment.finish_vehicle_assignment(task_kind text, p_task_id bigint, p_reservation_id bigint, p_outcome text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    res fulfillment.vehicle_assignment_reservations;
    norm_outcome text := btrim(coalesce(p_outcome, ''));
BEGIN
    IF p_reservation_id IS NULL THEN
        -- Legacy task without reservation: mark inventory resolved if present.
        UPDATE fulfillment.legacy_active_task_inventory
        SET resolved_at = clock_timestamp()
        WHERE kind = task_kind AND task_id = p_task_id AND resolved_at IS NULL;
        RETURN;
    END IF;
    IF char_length(norm_outcome) NOT BETWEEN 1 AND 64 THEN
        RAISE EXCEPTION 'invalid release outcome' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO res FROM fulfillment.vehicle_assignment_reservations
    WHERE id = p_reservation_id FOR UPDATE;
    IF NOT FOUND OR res.kind <> task_kind OR res.task_id <> p_task_id THEN
        RAISE EXCEPTION 'reservation mismatch' USING ERRCODE = '40001';
    END IF;
    IF res.released_at IS NOT NULL THEN
        IF res.release_outcome <> norm_outcome THEN
            RAISE EXCEPTION 'conflicting reservation release outcome' USING ERRCODE = '40001';
        END IF;
        RETURN;
    END IF;
    UPDATE fulfillment.vehicle_assignment_reservations
    SET released_at = clock_timestamp(), release_outcome = norm_outcome
    WHERE id = p_reservation_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.finish_vehicle_assignment(task_kind text, p_task_id bigint, p_reservation_id bigint, p_outcome text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    gate fulfillment.vehicle_assignment_activation;
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id = 1;
    SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id = cap_id;
    IF sel.vehicle_id IS NOT NULL THEN
        SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = sel.vehicle_id;
    END IF;
    RETURN jsonb_build_object(
        'active', gate.active,
        'revision', gate.revision,
        'selection', jsonb_build_object(
            'vehicleId', sel.vehicle_id,
            'revision', coalesce(sel.revision, 0)
        ),
        'identityRevision', v.identity_revision
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    gate fulfillment.vehicle_assignment_activation;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'operator');
    IF actor IS NULL THEN RAISE EXCEPTION 'assignment operator grant required' USING ERRCODE = '42501'; END IF;
    SELECT * INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id = 1;
    RETURN jsonb_build_object('active', gate.active, 'revision', gate.revision);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_captain_assignment() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF TG_OP='UPDATE' AND NEW.assignment_fenced IS DISTINCT FROM OLD.assignment_fenced THEN
  RAISE EXCEPTION 'assignment fence cannot be changed' USING ERRCODE='23514';
 END IF;
 IF NEW.stage NOT IN ('assigned','authorized','picked_up') THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN
  IF OLD.captain_id IS NOT DISTINCT FROM NEW.captain_id
   AND OLD.stage IN ('assigned','authorized','picked_up') THEN RETURN NEW; END IF;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:'||NEW.captain_id::text,0));
 IF EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.captain_id=NEW.captain_id
   AND d.stage IN ('assigned','authorized','picked_up') AND d.order_id<>NEW.order_id) THEN
  RAISE EXCEPTION 'Captain has an active assignment' USING ERRCODE='23505';
 END IF;
 NEW.assignment_fenced:=true;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.guard_captain_assignment() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_vehicle_assignment_task() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    v_task_kind text;
    v_task_id bigint;
    v_captain bigint;
    v_previous_captain bigint;
    v_reservation bigint;
    v_previous_reservation bigint;
    v_task_revision bigint;
    v_is_active boolean;
    v_was_active boolean := false;
    v_gate_active boolean;
BEGIN
    IF TG_TABLE_NAME = 'deliveries' THEN
        v_task_kind := 'store'; v_task_id := NEW.order_id; v_captain := NEW.captain_id;
        v_reservation := NEW.reservation_id;
        v_is_active := NEW.stage IN ('assigned', 'authorized', 'picked_up');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.stage IN ('assigned', 'authorized', 'picked_up');
            v_previous_captain := OLD.captain_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    ELSIF TG_TABLE_NAME = 'rides' THEN
        v_task_kind := 'ride'; v_task_id := NEW.id; v_captain := NEW.captain_person_id;
        v_reservation := NEW.reservation_id; v_task_revision := NEW.revision;
        v_is_active := NEW.status IN ('assigned', 'arrived', 'in_progress');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.status IN ('assigned', 'arrived', 'in_progress');
            v_previous_captain := OLD.captain_person_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    ELSE
        v_task_kind := 'parcel'; v_task_id := NEW.id; v_captain := NEW.captain_person_id;
        v_reservation := NEW.reservation_id; v_task_revision := NEW.revision;
        v_is_active := NEW.status IN ('accepted', 'in_transit', 'exception');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.status IN ('accepted', 'in_transit', 'exception');
            v_previous_captain := OLD.captain_person_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    END IF;
    IF v_is_active AND v_captain IS NOT NULL AND
       (NOT v_was_active OR v_captain IS DISTINCT FROM v_previous_captain) THEN
        PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:'||v_captain::text,0));
        IF EXISTS (SELECT FROM fulfillment.shopping_legacy_custody
            WHERE person_id=v_captain AND old_state IN ('grouped_assigned','delivered') AND resolved_at IS NULL) THEN
            RAISE EXCEPTION 'Captain has unresolved shopping custody' USING ERRCODE='40001';
        END IF;
    END IF;
    SELECT active INTO v_gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    IF NOT v_gate_active THEN RETURN NEW; END IF;
    IF v_was_active THEN
        IF v_is_active AND (v_captain, v_reservation) IS DISTINCT FROM (v_previous_captain, v_previous_reservation) THEN
            RAISE EXCEPTION 'active assignment binding cannot change' USING ERRCODE = '40001';
        END IF;
        IF NOT v_is_active THEN
            IF v_previous_reservation IS NOT NULL THEN
                IF NOT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations r
                    WHERE r.id = v_previous_reservation AND r.kind = v_task_kind AND r.task_id = v_task_id
                      AND r.captain_person_id = v_previous_captain AND r.released_at IS NOT NULL) THEN
                    RAISE EXCEPTION 'assignment must be released before leaving custody' USING ERRCODE = '40001';
                END IF;
            ELSIF NOT EXISTS (SELECT FROM fulfillment.legacy_active_task_inventory i
                WHERE i.kind = v_task_kind AND i.task_id = v_task_id
                  AND i.captain_person_id = v_previous_captain AND i.resolved_at IS NOT NULL) THEN
                RAISE EXCEPTION 'legacy assignment must be resolved' USING ERRCODE = '40001';
            END IF;
            RETURN NEW;
        END IF;
        IF v_previous_reservation IS NULL AND EXISTS (
            SELECT FROM fulfillment.legacy_active_task_inventory i WHERE i.kind = v_task_kind
              AND i.task_id = v_task_id AND i.captain_person_id = v_captain AND i.resolved_at IS NULL
        ) THEN RETURN NEW; END IF;
    ELSIF NOT v_is_active THEN
        RETURN NEW;
    END IF;
    IF v_task_kind = 'store' THEN
        SELECT revision + 1 INTO v_task_revision FROM commerce.orders WHERE id = v_task_id;
    END IF;
    IF v_reservation IS NULL OR NOT EXISTS (
        SELECT FROM fulfillment.vehicle_assignment_reservations r
        WHERE r.id = v_reservation AND r.kind = v_task_kind AND r.task_id = v_task_id
          AND r.captain_person_id = v_captain AND r.released_at IS NULL
          AND (v_was_active OR r.claim_revision = v_task_revision)
    ) THEN
        RAISE EXCEPTION 'active assignment requires a matching vehicle reservation' USING ERRCODE = '40001';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.guard_vehicle_assignment_task() FROM PUBLIC;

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

-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition_with_vehicle(subject uuid, target_order bigint, expected bigint, action text, target_store bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    actor bigint;
    owner_person bigint;
    next_revision bigint;
    gate_active boolean;
    receipt jsonb;
    res_id bigint;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR action IS NULL THEN RETURN -1; END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Event actor foreign keys need a Person key-share lock. Take it
    -- before the order, as checkout already locks the Person first.
    PERFORM 1 FROM identity.people WHERE id = actor FOR KEY SHARE;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so, m;
    IF NOT FOUND AND action NOT IN ('receive', 'pickup') THEN RETURN 0; END IF;

    IF action IN ('authorize', 'reoffer') THEN
        IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN RETURN 0; END IF;
        PERFORM 1 FROM identity.store_access_grants WHERE store_id = target_store
            AND person_id = actor AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSIF action IN ('request', 'withdraw', 'receive') THEN
        IF actor <> ord.customer_person_id OR target_store IS NOT NULL THEN RETURN 0; END IF;
    ELSIF action IN ('claim', 'pickup', 'decline') THEN
        IF target_store IS NOT NULL OR actor = ord.customer_person_id OR actor = owner_person OR
           (task.captain_id IS DISTINCT FROM actor AND
             NOT (action = 'claim' AND task.stage IS NOT DISTINCT FROM 'offered'
                  AND (task.target_captain_id IS NULL OR task.target_captain_id = actor)) AND
             NOT (action = 'decline' AND task.stage IS NOT DISTINCT FROM 'offered'
                  AND task.target_captain_id IS NOT NULL AND task.target_captain_id = actor) AND
             NOT (action = 'decline' AND ord.revision - 1 = expected AND EXISTS(
                 SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
                 AND e.actor_id = actor AND e.action = 'decline'
             ))) THEN RETURN 0; END IF;
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id = actor AND c.active
          AND (ord.delivery_source = 'bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
              FOR SHARE OF ms))
          AND (task.captain_id = actor OR action = 'decline' OR c.available_until > clock_timestamp())
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN 0; END IF;
        IF action = 'claim' THEN
            PERFORM 1 FROM fulfillment.captain_vehicles v
            WHERE v.captain_person_id = actor FOR SHARE;
            IF EXISTS (
                SELECT 1 FROM fulfillment.vehicle_safety_holds h
                WHERE h.captain_person_id = actor AND h.released_at IS NULL
            ) THEN RETURN 0; END IF;
        END IF;
    ELSE
        RETURN -1;
    END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
            AND e.actor_id = actor AND e.action = $4
        ) THEN
            IF action = 'claim' AND gate_active AND NOT EXISTS (
                SELECT FROM fulfillment.vehicle_assignment_reservations r
                WHERE r.kind = 'store' AND r.task_id = target_order
                  AND r.claim_revision = ord.revision AND r.captain_person_id = actor
                  AND (r.vehicle_id, r.selection_revision, r.identity_revision)
                      IS NOT DISTINCT FROM (p_vehicle_id, p_selection_revision, p_identity_revision)
            ) THEN RETURN -1; END IF;
            RETURN ord.revision;
        END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' THEN RETURN -1; END IF;

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn' OR
       (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           AND NOT finance.platform_cash_selected(target_order) THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM fulfillment.captains c
               LEFT JOIN fulfillment.memberships ms ON ms.person_id = c.person_id
                   AND ms.store_id = ord.store_id AND ms.active
               WHERE c.active AND c.person_id NOT IN (actor, owner_person)
                 AND c.available_until > clock_timestamp()
                 AND (ord.delivery_source = 'bthwani' OR ms.person_id IS NOT NULL)
                 AND NOT EXISTS (
                     SELECT 1 FROM fulfillment.vehicle_safety_holds h
                     WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL
                 )
                 AND (NOT gate_active OR EXISTS (SELECT FROM fulfillment.eligible_store_vehicle(c.person_id))))
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id, stage, target_captain_id, offer_expires_at,
            target_vehicle_id, target_selection_revision, target_identity_revision)
        VALUES (target_order, 'offered', NULL, clock_timestamp() + offer_window, NULL, NULL, NULL)
        ON CONFLICT (order_id) DO UPDATE
        SET stage = 'offered', target_captain_id = NULL, offer_expires_at = excluded.offer_expires_at,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries
        SET stage = 'withdrawn', target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL
        WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' OR task.offer_expires_at <= clock_timestamp() THEN RETURN -1; END IF;
        IF task.target_captain_id IS NOT NULL AND task.target_captain_id <> actor THEN RETURN 0; END IF;
        IF ord.delivery_source = 'bthwani' AND EXISTS (
            SELECT FROM finance.order_commission_terms t
            JOIN finance.store_agreement_versions v ON v.id = t.agreement_version_id
            WHERE t.order_id = target_order AND v.scope = 'synthetic_preview'
        ) AND NOT EXISTS (
            SELECT FROM finance.synthetic_captain_pay_policies p WHERE p.currency = ord.currency
        ) THEN RETURN -2; END IF;
        PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:' || actor::text, 0));
        IF EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.captain_id = actor
            AND d.stage IN ('assigned', 'authorized', 'picked_up') AND d.order_id <> target_order) THEN
            RETURN -1;
        END IF;
        res_id := NULL;
        IF gate_active THEN
            IF p_vehicle_id IS NULL OR p_selection_revision IS NULL OR p_identity_revision IS NULL THEN
                RAISE EXCEPTION 'vehicle binding required after activation' USING ERRCODE = '40001';
            END IF;
            IF task.target_captain_id IS NOT NULL AND (
                task.target_vehicle_id IS DISTINCT FROM p_vehicle_id
                OR task.target_selection_revision IS DISTINCT FROM p_selection_revision
                OR task.target_identity_revision IS DISTINCT FROM p_identity_revision
            ) THEN
                RAISE EXCEPTION 'targeted offer vehicle binding changed' USING ERRCODE = '40001';
            END IF;
            receipt := fulfillment.reserve_vehicle_assignment(
                'store', target_order, ord.revision + 1, actor,
                p_vehicle_id, p_selection_revision, p_identity_revision, NULL
            );
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;
        IF finance.platform_cash_selected(target_order) AND
           NOT finance.reserve_platform_cod(target_order, actor, ord.revision + 1) THEN
            IF res_id IS NOT NULL THEN
                RAISE EXCEPTION 'cod reservation failed' USING ERRCODE = '40001';
            END IF;
            RETURN -1;
        END IF;
        UPDATE fulfillment.deliveries
        SET stage = 'assigned', captain_id = actor, target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
            reservation_id = res_id
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN
            PERFORM finance.release_platform_cod(target_order);
            IF res_id IS NOT NULL THEN
                RAISE EXCEPTION 'offer expired' USING ERRCODE = '40001';
            END IF;
            RETURN -1;
        END IF;
    ELSIF action = 'decline' AND (task.stage = 'assigned' OR (task.stage = 'offered' AND task.target_captain_id IS NOT NULL AND task.target_captain_id = actor)) THEN
        PERFORM finance.release_platform_cod(target_order);
        IF task.stage = 'assigned' THEN
            PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'declined');
        END IF;
        UPDATE fulfillment.deliveries
        SET stage = 'withdrawn', captain_id = NULL, target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
            reservation_id = NULL
        WHERE order_id = target_order;
    ELSIF action = 'reoffer' AND task.stage IN ('assigned', 'authorized') THEN
        PERFORM finance.release_platform_cod(target_order);
        PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'reoffered');
        IF ord.handover_method = 'delivery' THEN
            UPDATE fulfillment.deliveries
            SET stage = 'offered', captain_id = NULL, target_captain_id = NULL,
                target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
                reservation_id = NULL, offer_expires_at = clock_timestamp() + offer_window
            WHERE order_id = target_order;
        ELSE
            UPDATE fulfillment.deliveries
            SET stage = 'withdrawn', captain_id = NULL, target_captain_id = NULL,
                target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
                reservation_id = NULL, offer_expires_at = NULL
            WHERE order_id = target_order;
        END IF;
    ELSIF action = 'authorize' AND task.stage = 'assigned' THEN
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id = task.captain_id AND c.active
          AND (ord.delivery_source = 'bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
              FOR SHARE OF ms))
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN -1; END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = task.captain_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = task.captain_id AND h.released_at IS NULL
        ) THEN RETURN -1; END IF;
        IF task.reservation_id IS NOT NULL AND EXISTS (
            SELECT 1 FROM fulfillment.vehicle_assignment_reservations vr
            JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = vr.vehicle_id AND h.released_at IS NULL
            WHERE vr.id = task.reservation_id
        ) THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'authorized' WHERE order_id = target_order;
    ELSIF action = 'pickup' AND task.stage = 'authorized' THEN
        UPDATE fulfillment.deliveries SET stage = 'picked_up' WHERE order_id = target_order;
    ELSIF action = 'receive' AND task.stage = 'picked_up' THEN
        PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'delivered');
        UPDATE fulfillment.deliveries SET stage = 'delivered' WHERE order_id = target_order;
    ELSE
        RETURN -1;
    END IF;
    next_revision := commerce.advance_delivery(target_order, action = 'receive');
    INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
    VALUES (target_order, next_revision, actor, action);
    RETURN next_revision;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.transition_with_vehicle(subject uuid, target_order bigint, expected bigint, action text, target_store bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_actor(subject uuid, required_role text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF required_role = 'safety' THEN
        PERFORM 1 FROM fulfillment.vehicle_safety_officers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'policy' THEN
        PERFORM 1 FROM fulfillment.vehicle_policy_publishers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'operator' THEN
        PERFORM 1 FROM fulfillment.vehicle_assignment_operators g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'document_reviewer' THEN
        PERFORM 1 FROM fulfillment.vehicle_assignment_document_reviewers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSE
        RETURN NULL;
    END IF;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_actor(subject uuid, required_role text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_replay(actor bigint, key uuid, scope_name text, intent jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE rec fulfillment.vehicle_assignment_commands;
BEGIN
    IF key IS NULL OR key = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'invalid request id' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO rec FROM fulfillment.vehicle_assignment_commands
    WHERE actor_id = actor AND request_id = key;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF rec.scope <> scope_name OR rec.command IS DISTINCT FROM intent THEN
        RAISE EXCEPTION 'request id reused with different input' USING ERRCODE = '40001';
    END IF;
    RETURN rec.result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_replay(actor bigint, key uuid, scope_name text, intent jsonb) FROM PUBLIC;
