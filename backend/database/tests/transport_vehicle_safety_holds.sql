\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

INSERT INTO identity.people(id) VALUES (98501), (98502), (98503);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('98501000-0000-4000-8000-000000000001', 98501), -- operator
    ('98502000-0000-4000-8000-000000000001', 98502), -- customer
    ('98503000-0000-4000-8000-000000000001', 98503); -- captain
INSERT INTO operators.operators(id, person_id, state) VALUES (98501, 98501, 'active');
INSERT INTO fulfillment.captains(person_id, active, available_until)
    VALUES (98503, true, clock_timestamp() + interval '1 hour');

DO $$
DECLARE
    op uuid := '98501000-0000-4000-8000-000000000001';
    cust uuid := '98502000-0000-4000-8000-000000000001';
    cap uuid := '98503000-0000-4000-8000-000000000001';
    city bigint;
    area bigint;
    ride_open jsonb;
    ride_active jsonb;
    parcel_open jsonb;
    parcel_active jsonb;
    hold jsonb;
    rev bigint;
BEGIN
    city := geography.create_city(op, 'YE', 'Transport Safety City');
    area := geography.create_service_area(op, city, 'Transport Safety Area');

    EXECUTE 'SET LOCAL ROLE scope_runtime';
    PERFORM fulfillment.upsert_captain_vehicle(cap, 'car', 'TR-500', 'Toyota', 'White', 0);

    -- Create two rides and two approved quoted parcels before safety hold
    ride_open := mobility.request_ride(cust, area, 'Pickup A', area, 'Dropoff A', 'economy');
    ride_active := mobility.request_ride(cust, area, 'Pickup B', area, 'Dropoff B', 'economy');

    parcel_open := logistics.create_parcel_request(cust, area, 'P1', area, 'D1', 'Receiver 1', 'Envelope', '98502000-0000-4000-8000-000000000011');
    parcel_open := logistics.operator_update_parcel((parcel_open->>'id')::bigint, (parcel_open->>'revision')::bigint, 'quoted', 500, 'YER', 'Quoted');
    parcel_open := logistics.approve_customer_parcel_quote(cust, (parcel_open->>'id')::bigint, (parcel_open->>'revision')::bigint);

    parcel_active := logistics.create_parcel_request(cust, area, 'P2', area, 'D2', 'Receiver 2', 'Keys', '98502000-0000-4000-8000-000000000012');
    parcel_active := logistics.operator_update_parcel((parcel_active->>'id')::bigint, (parcel_active->>'revision')::bigint, 'quoted', 600, 'YER', 'Quoted');
    parcel_active := logistics.approve_customer_parcel_quote(cust, (parcel_active->>'id')::bigint, (parcel_active->>'revision')::bigint);

    -- Accept one ride and one parcel BEFORE hold is placed (active custody)
    ride_active := mobility.captain_transition_ride(cap, (ride_active->>'id')::bigint, (ride_active->>'revision')::bigint, 'accept');
    parcel_active := logistics.captain_transition_parcel(cap, (parcel_active->>'id')::bigint, (parcel_active->>'revision')::bigint, 'accept');

    -- Place safety hold on captain vehicle
    hold := fulfillment.place_vehicle_safety_hold(op, '98500000-0000-4000-8000-000000000050', 98503, 1, 'Tire damage', 'Replace tires');

    -- Open ride/parcel offers must be hidden, while already-assigned active items remain visible
    ASSERT jsonb_array_length(mobility.captain_list_rides(cap)) = 1, 'only assigned ride should remain visible';
    ASSERT (mobility.captain_list_rides(cap)->0->>'id')::bigint = (ride_active->>'id')::bigint;
    ASSERT jsonb_array_length(logistics.captain_list_parcels(cap)) = 1, 'only assigned parcel should remain visible';
    ASSERT (logistics.captain_list_parcels(cap)->0->>'id')::bigint = (parcel_active->>'id')::bigint;

    -- Accepting open ride/parcel must fail with serialization_failure (40001)
    BEGIN
        PERFORM mobility.captain_transition_ride(cap, (ride_open->>'id')::bigint, (ride_open->>'revision')::bigint, 'accept');
        ASSERT false, 'safety-held captain must not accept new ride';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;
    BEGIN
        PERFORM logistics.captain_transition_parcel(cap, (parcel_open->>'id')::bigint, (parcel_open->>'revision')::bigint, 'accept');
        ASSERT false, 'safety-held captain must not accept new parcel';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;

    -- Already-assigned ride and parcel MUST complete safely despite active hold
    ride_active := mobility.captain_transition_ride(cap, (ride_active->>'id')::bigint, (ride_active->>'revision')::bigint, 'arrive');
    ride_active := mobility.captain_transition_ride(cap, (ride_active->>'id')::bigint, (ride_active->>'revision')::bigint, 'start');
    ride_active := mobility.captain_transition_ride(cap, (ride_active->>'id')::bigint, (ride_active->>'revision')::bigint, 'complete');
    ASSERT ride_active->>'status' = 'completed';

    parcel_active := logistics.captain_transition_parcel(cap, (parcel_active->>'id')::bigint, (parcel_active->>'revision')::bigint, 'pickup');
    parcel_active := logistics.captain_transition_parcel(cap, (parcel_active->>'id')::bigint, (parcel_active->>'revision')::bigint, 'deliver');
    ASSERT parcel_active->>'status' = 'delivered';

    -- Release safety hold -> open ride and parcel become visible and acceptable again
    PERFORM fulfillment.release_vehicle_safety_hold(op, '98500000-0000-4000-8000-000000000060', (hold->>'id')::bigint, 1, 'Tires replaced');
    ASSERT jsonb_array_length(mobility.captain_list_rides(cap)) = 2;
    ASSERT jsonb_array_length(logistics.captain_list_parcels(cap)) = 2;

    rev := (ride_open->>'revision')::bigint;
    ride_open := mobility.captain_transition_ride(cap, (ride_open->>'id')::bigint, rev, 'accept');
    ASSERT ride_open->>'status' = 'assigned';

    rev := (parcel_open->>'revision')::bigint;
    parcel_open := logistics.captain_transition_parcel(cap, (parcel_open->>'id')::bigint, rev, 'accept');
    ASSERT parcel_open->>'status' = 'accepted';
END;
$$;

ROLLBACK;
