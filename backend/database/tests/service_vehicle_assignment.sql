BEGIN;
SET LOCAL search_path = pg_catalog;

DO $$
DECLARE
    v_cap_a bigint; v_cap_b bigint;
    v_op_safety bigint; v_op_policy bigint; v_op_assign bigint; v_op_doc bigint; v_op_none bigint;
    v_sub_cap_a uuid := '00000000-0000-4000-8000-000000031301';
    v_sub_cap_b uuid := '00000000-0000-4000-8000-000000031302';
    v_sub_safety uuid := '00000000-0000-4000-8000-000000031303';
    v_sub_policy uuid := '00000000-0000-4000-8000-000000031304';
    v_sub_assign uuid := '00000000-0000-4000-8000-000000031305';
    v_sub_doc uuid := '00000000-0000-4000-8000-000000031306';
    v_sub_none uuid := '00000000-0000-4000-8000-000000031307';
    v_veh_id bigint;
    v_veh_rev bigint;
    v_sel_rev bigint;
    v_doc_id bigint;
    v_hold_id bigint;
    v_res jsonb;
    v_res_id bigint;
    v_tmp jsonb;
    v_err text;
    v_store_policy jsonb := '{"vehicleTypes":["motorcycle","car"],"documents":[{"type":"vehicle_registration","expiry":"inclusive"}],"timeZone":"UTC"}'::jsonb;
    v_ride_policy jsonb := '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC","rideClasses":{"economy":["car"]}}'::jsonb;
    v_parcel_policy jsonb := '{"vehicleTypes":["motorcycle","car"],"documents":[],"timeZone":"UTC"}'::jsonb;
BEGIN
    -- 1. Default state: inactive gate, version 0 policies, no seeded grants.
    IF (SELECT active FROM fulfillment.vehicle_assignment_activation WHERE id = 1) THEN
        RAISE EXCEPTION 'activation must start inactive';
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.vehicle_service_policy_heads WHERE version <> 0) THEN
        RAISE EXCEPTION 'policy heads must start at version 0';
    END IF;

    -- 2. Privilege boundaries for scope_runtime.
    IF has_table_privilege('scope_runtime', 'fulfillment.vehicle_assignment_reservations', 'SELECT')
       OR has_table_privilege('scope_runtime', 'fulfillment.vehicle_assignment_activation', 'UPDATE')
       OR has_table_privilege('scope_runtime', 'fulfillment.registered_vehicle_holds', 'INSERT')
       OR has_table_privilege('scope_runtime', 'fulfillment.assignment_documents', 'UPDATE')
       OR has_table_privilege('scope_runtime', 'fulfillment.vehicle_service_policies', 'INSERT')
       OR has_function_privilege('scope_runtime', 'fulfillment.reserve_vehicle_assignment(text,bigint,bigint,bigint,bigint,bigint,bigint,text)', 'EXECUTE')
       OR has_function_privilege('scope_runtime', 'fulfillment.finish_vehicle_assignment(text,bigint,bigint,text)', 'EXECUTE') THEN
        RAISE EXCEPTION 'scope_runtime has excessive vehicle assignment privileges';
    END IF;

    -- Fixtures
    v_cap_a := 99701; v_cap_b := 99702;
    v_op_safety := 99703; v_op_policy := 99704;
    v_op_assign := 99705; v_op_doc := 99706; v_op_none := 99707;
    INSERT INTO identity.people(id) VALUES
        (v_cap_a), (v_cap_b), (v_op_safety), (v_op_policy),
        (v_op_assign), (v_op_doc), (v_op_none);

    INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
        (v_sub_cap_a, v_cap_a), (v_sub_cap_b, v_cap_b),
        (v_sub_safety, v_op_safety), (v_sub_policy, v_op_policy),
        (v_sub_assign, v_op_assign), (v_sub_doc, v_op_doc), (v_sub_none, v_op_none);

    INSERT INTO fulfillment.captains(person_id, active, available_until) VALUES
        (v_cap_a, true, clock_timestamp() + interval '1 hour'),
        (v_cap_b, true, clock_timestamp() + interval '1 hour');

    INSERT INTO operators.operators(id, person_id, state) VALUES
        (v_op_safety, v_op_safety, 'active'),
        (v_op_policy, v_op_policy, 'active'),
        (v_op_assign, v_op_assign, 'active'),
        (v_op_doc, v_op_doc, 'active'),
        (v_op_none, v_op_none, 'active');

    INSERT INTO fulfillment.vehicle_identity_authorities(namespace, label, active)
    VALUES ('va_test_auth', 'VA Test Authority', true);
    INSERT INTO fulfillment.vehicle_registry_reviewers(person_id, active) VALUES (v_op_doc, true);
    INSERT INTO fulfillment.vehicle_safety_officers(person_id, active) VALUES (v_op_safety, true);
    INSERT INTO fulfillment.vehicle_policy_publishers(person_id, active) VALUES (v_op_policy, true);
    INSERT INTO fulfillment.vehicle_assignment_operators(person_id, active) VALUES (v_op_assign, true);
    INSERT INTO fulfillment.vehicle_assignment_document_reviewers(person_id, active) VALUES (v_op_doc, true);

    -- 3. Unauthorized actor denied (42501).
    v_err := NULL;
    BEGIN
        PERFORM fulfillment.publish_vehicle_service_policy(v_sub_none, '10000000-0000-4000-8000-000000031301', 'store', 0, v_store_policy);
    EXCEPTION WHEN insufficient_privilege THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '42501' THEN RAISE EXCEPTION 'expected 42501 for ungranted policy publish, got %', v_err; END IF;

    v_err := NULL;
    BEGIN
        PERFORM fulfillment.activate_vehicle_assignment(v_sub_none, '10000000-0000-4000-8000-000000031302', 1);
    EXCEPTION WHEN insufficient_privilege THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '42501' THEN RAISE EXCEPTION 'expected 42501 for ungranted activate, got %', v_err; END IF;

    -- 4. Register, verify and select vehicle for Cap A.
    v_tmp := fulfillment.register_vehicle(v_sub_cap_a, '20000000-0000-4000-8000-000000031301', 'car', 'VA-100', 'Sedan X', 'white');
    v_veh_id := (v_tmp ->> 'id')::bigint;
    v_veh_rev := (v_tmp ->> 'revision')::bigint;
    v_tmp := fulfillment.review_registered_vehicle(v_sub_doc, '20000000-0000-4000-8000-000000031302', v_veh_id, v_veh_rev, 'verified', 'ok', 'va_test_auth', 'VAREF100', NULL);
    v_tmp := fulfillment.select_registered_vehicle(v_sub_cap_a, '20000000-0000-4000-8000-000000031303', v_veh_id, 0);
    v_sel_rev := (v_tmp ->> 'revision')::bigint;

    -- 5. Activation blocked until all 3 policies are published.
    v_err := NULL;
    BEGIN
        PERFORM fulfillment.activate_vehicle_assignment(v_sub_assign, '30000000-0000-4000-8000-000000031301', 1);
    EXCEPTION WHEN serialization_failure THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '40001' THEN RAISE EXCEPTION 'expected 40001 when activating without policies, got %', v_err; END IF;

    -- 6. Publish versioned policies + replay idempotently.
    v_tmp := fulfillment.publish_vehicle_service_policy(v_sub_policy, '30000000-0000-4000-8000-000000031302', 'store', 0, v_store_policy);
    IF (v_tmp ->> 'version')::bigint <> 1 THEN RAISE EXCEPTION 'expected store policy v1'; END IF;
    v_tmp := fulfillment.publish_vehicle_service_policy(v_sub_policy, '30000000-0000-4000-8000-000000031302', 'store', 0, v_store_policy);
    IF (v_tmp ->> 'version')::bigint <> 1 THEN RAISE EXCEPTION 'expected idempotent store policy replay'; END IF;
    PERFORM fulfillment.publish_vehicle_service_policy(v_sub_policy, '30000000-0000-4000-8000-000000031303', 'ride', 0, v_ride_policy);
    PERFORM fulfillment.publish_vehicle_service_policy(v_sub_policy, '30000000-0000-4000-8000-000000031304', 'parcel', 0, v_parcel_policy);

    -- 7. Missing required vehicle document blocks store reservation.
    v_err := NULL;
    BEGIN
        PERFORM fulfillment.reserve_vehicle_assignment('store', 901, 2, v_cap_a, v_veh_id, v_sel_rev, 1, NULL);
    EXCEPTION WHEN serialization_failure THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '40001' THEN RAISE EXCEPTION 'expected 40001 for missing doc, got %', v_err; END IF;

    -- Submit and verify registration document.
    v_tmp := fulfillment.submit_captain_assignment_document(
        v_sub_cap_a, '40000000-0000-4000-8000-000000031301',
        v_veh_id, 1, 'vehicle_registration', 'REG-100', (clock_timestamp() + interval '30 days')::date, 0
    );
    v_doc_id := (v_tmp ->> 'id')::bigint;
    v_tmp := fulfillment.review_assignment_document(
        v_sub_doc, '40000000-0000-4000-8000-000000031302', v_doc_id, 1, 'verified', 'verified ok'
    );
    IF v_tmp ->> 'state' <> 'verified' THEN RAISE EXCEPTION 'expected verified doc'; END IF;

    -- 8. Place & enforce registered vehicle hold, then release.
    v_tmp := fulfillment.place_registered_vehicle_hold(
        v_sub_safety, '50000000-0000-4000-8000-000000031301', v_veh_id, 1, 'brake check', 'pass inspection'
    );
    v_hold_id := (v_tmp ->> 'id')::bigint;
    v_err := NULL;
    BEGIN
        PERFORM fulfillment.reserve_vehicle_assignment('store', 901, 2, v_cap_a, v_veh_id, v_sel_rev, 1, NULL);
    EXCEPTION WHEN serialization_failure THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '40001' THEN RAISE EXCEPTION 'expected 40001 for active vehicle hold, got %', v_err; END IF;

    v_tmp := fulfillment.release_registered_vehicle_hold(
        v_sub_safety, '50000000-0000-4000-8000-000000031302', v_hold_id, 1, 'inspection passed'
    );
    IF (v_tmp ->> 'active')::boolean THEN RAISE EXCEPTION 'expected released hold'; END IF;

    -- 9. Reserve, idempotent replay, second active conflict, and identity lock.
    v_res := fulfillment.reserve_vehicle_assignment('store', 901, 2, v_cap_a, v_veh_id, v_sel_rev, 1, NULL);
    v_res_id := (v_res ->> 'reservationId')::bigint;
    IF (fulfillment.reserve_vehicle_assignment('store', 901, 2, v_cap_a, v_veh_id, v_sel_rev, 1, NULL) ->> 'reservationId')::bigint <> v_res_id THEN
        RAISE EXCEPTION 'expected idempotent reservation replay';
    END IF;

    v_err := NULL;
    BEGIN
        PERFORM fulfillment.reserve_vehicle_assignment('ride', 902, 2, v_cap_a, v_veh_id, v_sel_rev, 1, 'economy');
    EXCEPTION WHEN serialization_failure THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '40001' THEN RAISE EXCEPTION 'expected 40001 for second active reservation, got %', v_err; END IF;

    v_err := NULL;
    BEGIN
        UPDATE fulfillment.registered_vehicles SET plate_number = 'VA-999' WHERE id = v_veh_id;
    EXCEPTION WHEN serialization_failure THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '40001' THEN RAISE EXCEPTION 'expected 40001 when editing reserved vehicle identity, got %', v_err; END IF;

    -- 10. Release rejects mismatch & conflicting outcome, succeeds on match.
    v_err := NULL;
    BEGIN
        PERFORM fulfillment.finish_vehicle_assignment('store', 999, v_res_id, 'delivered');
    EXCEPTION WHEN serialization_failure THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '40001' THEN RAISE EXCEPTION 'expected 40001 for mismatched release task, got %', v_err; END IF;

    PERFORM fulfillment.finish_vehicle_assignment('store', 901, v_res_id, 'delivered');
    PERFORM fulfillment.finish_vehicle_assignment('store', 901, v_res_id, 'delivered');

    v_err := NULL;
    BEGIN
        PERFORM fulfillment.finish_vehicle_assignment('store', 901, v_res_id, 'declined');
    EXCEPTION WHEN serialization_failure THEN v_err := SQLSTATE; END;
    IF v_err IS DISTINCT FROM '40001' THEN RAISE EXCEPTION 'expected 40001 for conflicting release outcome, got %', v_err; END IF;

    -- 11. After release, vehicle can be reserved again for a new task generation.
    v_res := fulfillment.reserve_vehicle_assignment('ride', 902, 2, v_cap_a, v_veh_id, v_sel_rev, 1, 'economy');
    PERFORM fulfillment.finish_vehicle_assignment('ride', 902, (v_res ->> 'reservationId')::bigint, 'completed');

    -- 12. Activate gate and verify activation context.
    v_tmp := fulfillment.activate_vehicle_assignment(v_sub_assign, '60000000-0000-4000-8000-000000031301', 1);
    IF NOT (v_tmp ->> 'active')::boolean OR (v_tmp ->> 'revision')::bigint <> 2 THEN
        RAISE EXCEPTION 'expected active gate revision 2';
    END IF;
    v_tmp := fulfillment.get_captain_vehicle_assignment_context(v_sub_cap_a);
    IF NOT (v_tmp ->> 'active')::boolean OR (v_tmp ->> 'identityRevision')::bigint <> 1 THEN
        RAISE EXCEPTION 'unexpected captain assignment context: %', v_tmp;
    END IF;
END;
$$;

ROLLBACK;
