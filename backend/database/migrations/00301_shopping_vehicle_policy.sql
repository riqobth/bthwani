-- +goose Up
-- Extend the existing vehicle authority to shopping groups. No policy or
-- activation is inferred. Serialize document changes with eligibility checks.
ALTER TABLE fulfillment.vehicle_service_policy_heads DROP CONSTRAINT vehicle_service_policy_heads_service_check,
  ADD CONSTRAINT vehicle_service_policy_heads_service_check CHECK (service IN ('store','ride','parcel','shopping'));
INSERT INTO fulfillment.vehicle_service_policy_heads(service,version) VALUES ('shopping',0);
ALTER TABLE fulfillment.vehicle_assignment_reservations DROP CONSTRAINT vehicle_assignment_reservations_kind_check,
  ADD CONSTRAINT vehicle_assignment_reservations_kind_check CHECK (kind IN ('store','ride','parcel','shopping'));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.validate_vehicle_service_policy(service_name text, rules jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
DECLARE
    v_types jsonb;
    v_docs jsonb;
    v_tz text;
    v_item jsonb;
    v_type text;
    v_expiry text;
    v_seen_docs text[] := ARRAY[]::text[];
    v_rc jsonb;
    v_class text;
    v_class_types jsonb;
BEGIN
    IF service_name IS NULL OR service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    IF rules IS NULL OR jsonb_typeof(rules) <> 'object' THEN
        RAISE EXCEPTION 'invalid policy object' USING ERRCODE = '22023';
    END IF;
    IF NOT (rules ? 'vehicleTypes' AND rules ? 'documents' AND rules ? 'timeZone') THEN
        RAISE EXCEPTION 'missing required policy fields' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT FROM jsonb_object_keys(rules) k
               WHERE k NOT IN ('vehicleTypes', 'documents', 'timeZone', 'rideClasses')) THEN
        RAISE EXCEPTION 'unexpected policy field' USING ERRCODE = '22023';
    END IF;
    v_types := rules -> 'vehicleTypes';
    v_docs := rules -> 'documents';
    v_tz := rules ->> 'timeZone';
    IF jsonb_typeof(v_types) <> 'array' OR jsonb_array_length(v_types) > 4 THEN
        RAISE EXCEPTION 'invalid vehicleTypes' USING ERRCODE = '22023';
    END IF;
    FOR v_type IN SELECT jsonb_array_elements_text(v_types) LOOP
        IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
            RAISE EXCEPTION 'invalid vehicle type in policy' USING ERRCODE = '22023';
        END IF;
    END LOOP;
    IF v_tz IS NULL OR char_length(v_tz) NOT BETWEEN 1 AND 80 OR NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = v_tz
    ) THEN
        RAISE EXCEPTION 'invalid timezone in policy' USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_docs) <> 'array' OR jsonb_array_length(v_docs) > 3 THEN
        RAISE EXCEPTION 'invalid documents rules' USING ERRCODE = '22023';
    END IF;
    FOR v_item IN SELECT jsonb_array_elements(v_docs) LOOP
        IF jsonb_typeof(v_item) <> 'object' OR NOT (v_item ? 'type' AND v_item ? 'expiry')
           OR EXISTS (SELECT FROM jsonb_object_keys(v_item) k WHERE k NOT IN ('type', 'expiry')) THEN
            RAISE EXCEPTION 'invalid document rule' USING ERRCODE = '22023';
        END IF;
        v_type := v_item ->> 'type';
        v_expiry := v_item ->> 'expiry';
        IF v_type IS NULL OR v_type NOT IN ('driver_license', 'vehicle_registration', 'insurance')
           OR v_expiry IS NULL OR v_expiry NOT IN ('ignore', 'inclusive', 'exclusive')
           OR v_type = ANY(v_seen_docs) THEN
            RAISE EXCEPTION 'invalid or duplicate document rule' USING ERRCODE = '22023';
        END IF;
        v_seen_docs := array_append(v_seen_docs, v_type);
    END LOOP;
    IF rules ? 'rideClasses' AND rules -> 'rideClasses' IS NOT NULL THEN
        IF service_name <> 'ride' OR jsonb_typeof(rules -> 'rideClasses') <> 'object' THEN
            RAISE EXCEPTION 'invalid rideClasses' USING ERRCODE = '22023';
        END IF;
        v_rc := rules -> 'rideClasses';
        FOR v_class IN SELECT jsonb_object_keys(v_rc) LOOP
            IF v_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
                RAISE EXCEPTION 'invalid ride class' USING ERRCODE = '22023';
            END IF;
            v_class_types := v_rc -> v_class;
            IF jsonb_typeof(v_class_types) <> 'array' OR jsonb_array_length(v_class_types) > 4 THEN
                RAISE EXCEPTION 'invalid ride class vehicleTypes' USING ERRCODE = '22023';
            END IF;
            FOR v_type IN SELECT jsonb_array_elements_text(v_class_types) LOOP
                IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
                    RAISE EXCEPTION 'invalid ride class vehicle type' USING ERRCODE = '22023';
                END IF;
            END LOOP;
        END LOOP;
    END IF;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.get_captain_vehicle_service_policy(subject uuid, service_name text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE cap_id bigint;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    RETURN fulfillment.vehicle_service_policy_json(service_name);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.get_operator_vehicle_service_policy(subject uuid, service_name text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE actor bigint;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'policy');
    IF actor IS NULL THEN RAISE EXCEPTION 'policy publisher grant required' USING ERRCODE = '42501'; END IF;
    IF service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    RETURN fulfillment.vehicle_service_policy_json(service_name);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.activate_vehicle_assignment(
    subject uuid,
    request_id uuid,
    expected_revision bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.reserve_vehicle_assignment(
    task_kind text,
    p_task_id bigint,
    p_claim_revision bigint,
    p_captain bigint,
    p_vehicle_id bigint,
    p_selection_revision bigint,
    p_identity_revision bigint,
    p_ride_class text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.check_vehicle_assignment_policy(
    service_name text,
    v fulfillment.registered_vehicles,
    ride_class text DEFAULT NULL
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    head fulfillment.vehicle_service_policy_heads;
    pol fulfillment.vehicle_service_policies;
    v_rule jsonb;
    v_doc_type text;
    v_expiry text;
    v_today date;
    v_allowed boolean;
    v_doc_ok boolean;
BEGIN
    PERFORM pg_advisory_xact_lock_shared(81312, 1);
    SELECT * INTO head FROM fulfillment.vehicle_service_policy_heads
    WHERE service = service_name FOR SHARE;
    IF NOT FOUND OR head.version = 0 THEN
        RAISE EXCEPTION 'service vehicle policy not published' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO pol FROM fulfillment.vehicle_service_policies
    WHERE service = service_name AND version = head.version;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'service vehicle policy missing' USING ERRCODE = '40001';
    END IF;

    v_allowed := EXISTS (
        SELECT 1 FROM jsonb_array_elements_text(pol.policy -> 'vehicleTypes') t(val)
        WHERE t.val = v.vehicle_type
    );
    IF NOT v_allowed THEN
        RAISE EXCEPTION 'vehicle type not allowed by service policy' USING ERRCODE = '40001';
    END IF;

    IF service_name = 'ride' AND ride_class IS NOT NULL THEN
        IF NOT (pol.policy ? 'rideClasses') OR NOT ((pol.policy -> 'rideClasses') ? ride_class) THEN
            RAISE EXCEPTION 'ride class not configured in service policy' USING ERRCODE = '40001';
        END IF;
        v_allowed := EXISTS (
            SELECT 1 FROM jsonb_array_elements_text((pol.policy -> 'rideClasses') -> ride_class) t(val)
            WHERE t.val = v.vehicle_type
        );
        IF NOT v_allowed THEN
            RAISE EXCEPTION 'vehicle type not allowed for ride class' USING ERRCODE = '40001';
        END IF;
    END IF;

    v_today := (clock_timestamp() AT TIME ZONE (pol.policy ->> 'timeZone'))::date;
    FOR v_rule IN SELECT jsonb_array_elements(pol.policy -> 'documents') LOOP
        v_doc_type := v_rule ->> 'type';
        v_expiry := v_rule ->> 'expiry';
        -- Only the latest logical document can establish eligibility.
        SELECT EXISTS (
            SELECT 1 FROM (
                SELECT d.* FROM fulfillment.assignment_documents d
                WHERE d.captain_person_id = v.captain_person_id AND d.doc_type = v_doc_type
                  AND ((v_doc_type = 'driver_license' AND d.vehicle_id IS NULL)
                    OR (v_doc_type <> 'driver_license' AND d.vehicle_id = v.id))
                ORDER BY d.id DESC LIMIT 1
            ) d
            WHERE d.state = 'verified'
              AND (v_doc_type = 'driver_license' OR d.identity_revision = v.identity_revision)
              AND (
                  v_expiry = 'ignore'
                  OR (v_expiry = 'inclusive' AND d.expires_on IS NOT NULL AND d.expires_on >= v_today)
                  OR (v_expiry = 'exclusive' AND d.expires_on IS NOT NULL AND d.expires_on > v_today)
              )
        ) INTO v_doc_ok;
        IF NOT v_doc_ok THEN
            RAISE EXCEPTION 'required vehicle document missing or expired' USING ERRCODE = '40001';
        END IF;
    END LOOP;
    RETURN pol.version;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.submit_captain_assignment_document(
    subject uuid,
    request_id uuid,
    p_vehicle_id bigint,
    p_identity_revision bigint,
    p_doc_type text,
    p_doc_number text,
    p_expires_on date,
    p_expected_revision bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.review_assignment_document(
    subject uuid,
    request_id uuid,
    p_doc_id bigint,
    p_expected_revision bigint,
    p_decision text,
    p_note text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

REVOKE ALL ON FUNCTION fulfillment.reserve_vehicle_assignment(text,bigint,bigint,bigint,bigint,bigint,bigint,text) FROM PUBLIC,scope_runtime;
