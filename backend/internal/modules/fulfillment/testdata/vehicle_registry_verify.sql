-- Unified vehicle registry verification (Issue #55).
-- Run inside a transaction that rolls back at the end.
BEGIN;

DO $$
DECLARE
    cap_sub uuid := '11111111-1111-4111-8111-111111111111';
    rev_sub uuid := '22222222-2222-4222-8222-222222222222';
    cap_id bigint;
    rev_id bigint;
    veh1 jsonb;
    veh2 jsonb;
    veh1_id bigint;
    veh2_id bigint;
    veh1_upd jsonb;
    veh1_replay jsonb;
    doc_res jsonb;
    insp_res jsonb;
    insp_replay jsonb;
    fuel_res jsonb;
    fuel_replay jsonb;
    hold_res jsonb;
    hold_id bigint;
    rem_res jsonb;
    elig record;
BEGIN
    -- 1. Confirm legacy duplicate tables and sync trigger/function are gone.
    IF to_regclass('fulfillment.captain_vehicles') IS NOT NULL
       OR to_regclass('fulfillment.captain_vehicle_documents') IS NOT NULL
       OR to_regclass('fulfillment.vehicle_document_review_history') IS NOT NULL
       OR to_regclass('fulfillment.vehicle_safety_holds') IS NOT NULL
       OR to_regclass('fulfillment.legacy_vehicle_hold_bindings') IS NOT NULL THEN
        RAISE EXCEPTION 'legacy vehicle tables still exist';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'fulfillment' AND p.proname = 'sync_legacy_vehicle_registry') THEN
        RAISE EXCEPTION 'sync_legacy_vehicle_registry still exists';
    END IF;

    -- Seed synthetic captain and operator with required grants.
    INSERT INTO identity.people(id) VALUES (990001), (990002) ON CONFLICT DO NOTHING;
    cap_id := 990001;
    rev_id := 990002;
    INSERT INTO identity.identity_links(provider_subject, person_id) VALUES (cap_sub, cap_id), (rev_sub, rev_id);
    INSERT INTO operators.operators(id, person_id, state) VALUES (990002, rev_id, 'active');
    INSERT INTO fulfillment.captains(person_id, active, available_until)
        VALUES (cap_id, true, clock_timestamp() + interval '1 hour');
    INSERT INTO fulfillment.vehicle_registry_reviewers(person_id, active) VALUES (rev_id, true);
    INSERT INTO fulfillment.vehicle_safety_officers(person_id, active) VALUES (rev_id, true);
    INSERT INTO fulfillment.vehicle_assignment_document_reviewers(person_id, active) VALUES (rev_id, true);
    INSERT INTO fulfillment.vehicle_identity_authorities(namespace, label, active)
        VALUES ('verify_reg', 'Verify Registry Authority', true) ON CONFLICT DO NOTHING;

    -- 2. Personal maintenance reminder works without any vehicle record.
    rem_res := fulfillment.captain_maintenance_reminder(cap_sub, true, 0, DATE '2027-01-15');
    IF rem_res->>'nextDue' <> '2027-01-15' OR (rem_res->>'revision')::bigint <> 1 THEN
        RAISE EXCEPTION 'unexpected maintenance reminder: %', rem_res;
    END IF;

    -- 3. Register two vehicles directly in fulfillment.registered_vehicles.
    veh1 := fulfillment.register_vehicle(cap_sub, '33333333-3333-4333-8333-333333333301', 'motorcycle', 'ABC-101', 'Honda 2024', 'Red');
    veh1_id := (veh1->>'id')::bigint;
    veh2 := fulfillment.register_vehicle(cap_sub, '33333333-3333-4333-8333-333333333302', 'car', 'ABC-202', 'Toyota 2024', 'White');
    veh2_id := (veh2->>'id')::bigint;

    -- Verify idempotent replay returns identical result.
    IF fulfillment.register_vehicle(cap_sub, '33333333-3333-4333-8333-333333333301', 'motorcycle', 'ABC-101', 'Honda 2024', 'Red') <> veh1 THEN
        RAISE EXCEPTION 'register_vehicle replay mismatch';
    END IF;

    -- Update vehicle 1 directly without any legacy captain_vehicles sync.
    veh1_upd := fulfillment.update_registered_vehicle(cap_sub, '33333333-3333-4333-8333-333333333303', veh1_id, 1, 'motorcycle', 'ABC-101', 'Honda 2024', 'Blue');
    IF (veh1_upd->>'revision')::bigint <> 2 OR veh1_upd->>'color' <> 'Blue' THEN
        RAISE EXCEPTION 'unexpected color update: %', veh1_upd;
    END IF;
    veh1_replay := fulfillment.update_registered_vehicle(cap_sub, '33333333-3333-4333-8333-333333333303', veh1_id, 1, 'motorcycle', 'ABC-101', 'Honda 2024', 'Blue');
    IF veh1_replay <> veh1_upd THEN
        RAISE EXCEPTION 'update_registered_vehicle replay mismatch';
    END IF;

    -- Verify both vehicles.
    PERFORM fulfillment.review_registered_vehicle(rev_sub, '44444444-4444-4444-8444-444444444401', veh1_id, 2, 'verified', 'ok', 'verify_reg', 'VREF101', NULL);
    PERFORM fulfillment.review_registered_vehicle(rev_sub, '44444444-4444-4444-8444-444444444402', veh2_id, 1, 'verified', 'ok', 'verify_reg', 'VREF202', NULL);

    -- 4. Select vehicle 1 and verify safety hold only blocks vehicle 1, not the captain.
    PERFORM fulfillment.select_registered_vehicle(cap_sub, '55555555-5555-4555-8555-555555555501', veh1_id, 0);
    hold_res := fulfillment.place_registered_vehicle_hold(rev_sub, '66666666-6666-4666-8666-666666666601', veh1_id, 1, 'Brake inspection required', 'Submit brake clearance');
    hold_id := (hold_res->>'id')::bigint;
    IF hold_id IS NULL THEN RAISE EXCEPTION 'hold was not created: %', hold_res; END IF;

    SELECT * INTO elig FROM fulfillment.eligible_store_vehicle(cap_id);
    IF FOUND THEN
        RAISE EXCEPTION 'blocked vehicle 1 must not be eligible';
    END IF;

    -- Captain remains active.
    IF NOT EXISTS (SELECT 1 FROM fulfillment.captains WHERE person_id = cap_id AND active) THEN
        RAISE EXCEPTION 'captain must remain active when a vehicle is blocked';
    END IF;

    -- Release hold on vehicle 1.
    PERFORM fulfillment.release_registered_vehicle_hold(rev_sub, '66666666-6666-4666-8666-666666666602', hold_id, 1, 'Brakes repaired');

    -- 5. Assignment documents bind directly to registered_vehicles(id).
    doc_res := fulfillment.submit_captain_assignment_document(cap_sub, '77777777-7777-4777-8777-777777777701', veh1_id, 1, 'vehicle_registration', 'REG-101', DATE '2028-01-01', 0);
    IF (doc_res->>'vehicleId')::bigint <> veh1_id THEN
        RAISE EXCEPTION 'assignment doc not bound to vehicle1: %', doc_res;
    END IF;

    -- 6. Inspection report binds directly to registered_vehicles(id) with idempotent replay.
    insp_res := fulfillment.submit_vehicle_inspection(cap_sub, '88888888-8888-4888-8888-888888888801', veh1_id, 3, 'reported', 'Rear light dim');
    insp_replay := fulfillment.submit_vehicle_inspection(cap_sub, '88888888-8888-4888-8888-888888888801', veh1_id, 3, 'reported', 'Rear light dim');
    IF (insp_res->>'vehicleId')::bigint <> veh1_id OR insp_res <> insp_replay THEN
        RAISE EXCEPTION 'inspection report failed: % / %', insp_res, insp_replay;
    END IF;

    -- 7. Fuel report binds directly to registered_vehicles(id) with idempotent replay.
    fuel_res := fulfillment.record_vehicle_fuel(rev_sub, '99999999-9999-4999-8999-999999999901', cap_id, veh1_id, 3, 'petrol', 12000, 5000, CURRENT_DATE, 'REF-101');
    fuel_replay := fulfillment.record_vehicle_fuel(rev_sub, '99999999-9999-4999-8999-999999999901', cap_id, veh1_id, 3, 'petrol', 12000, 5000, CURRENT_DATE, 'REF-101');
    IF (fuel_res->>'vehicleId')::bigint <> veh1_id OR fuel_res <> fuel_replay THEN
        RAISE EXCEPTION 'fuel report failed: % / %', fuel_res, fuel_replay;
    END IF;

    -- 8. Identity change increments identity_revision and clears selection.
    veh1_upd := fulfillment.update_registered_vehicle(cap_sub, '33333333-3333-4333-8333-333333333304', veh1_id, 3, 'motorcycle', 'ABC-999', 'Honda 2024', 'Blue');
    IF (veh1_upd->>'identityRevision')::bigint <> 2 OR veh1_upd->>'verificationState' <> 'pending' THEN
        RAISE EXCEPTION 'identity change did not reset verification: %', veh1_upd;
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.vehicle_registry_selections WHERE captain_person_id = cap_id AND vehicle_id IS NOT NULL) THEN
        RAISE EXCEPTION 'identity change did not clear active selection';
    END IF;

    RAISE NOTICE 'PASS vehicle_registry_verify.sql';
END $$;

ROLLBACK;
