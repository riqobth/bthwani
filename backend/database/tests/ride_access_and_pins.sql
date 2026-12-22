\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99601),(99602),(99603);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99601000-0000-4000-8000-000000000001',99601),
 ('99602000-0000-4000-8000-000000000001',99602),
 ('99603000-0000-4000-8000-000000000001',99603);
INSERT INTO operators.operators(id,person_id,state) VALUES (99603,99603,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (99602,true,now()+interval '1 hour');

DO $$
#variable_conflict use_variable
DECLARE
    customer uuid := '99601000-0000-4000-8000-000000000001';
    captain  uuid := '99602000-0000-4000-8000-000000000001';
    op       uuid := '99603000-0000-4000-8000-000000000001';
    req_full uuid := gen_random_uuid();
    req_leg6 uuid := gen_random_uuid();
    req_leg7 uuid := gen_random_uuid();
    city bigint;
    area bigint;
    r jsonb;
    r_replay jsonb;
    r_id bigint;
    offers jsonb;
    offer jsonb;
    assigned jsonb;
BEGIN
    city := geography.create_city(op, 'YE', 'مدينة دبابيس الرحلات');
    area := geography.create_service_area(op, city, 'منطقة دبابيس الرحلات');

    -- Half-pair pickup coordinates rejected.
    BEGIN
        PERFORM mobility.request_ride(
            customer, area, 'حي حدة', area, 'التحرير', 'economy', gen_random_uuid(),
            'البوابة الغربية', 15.3547, NULL,
            'موقف الفندق', 15.3694, 44.1910
        );
        ASSERT false, 'half-pair pickup coords must be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Out-of-range dropoff latitude rejected.
    BEGIN
        PERFORM mobility.request_ride(
            customer, area, 'حي حدة', area, 'التحرير', 'economy', gen_random_uuid(),
            NULL, NULL, NULL,
            'موقف الفندق', 91.0, 44.1910
        );
        ASSERT false, 'out-of-range latitude must be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Overlong access note rejected.
    BEGIN
        PERFORM mobility.request_ride(
            customer, area, 'حي حدة', area, 'التحرير', 'economy', gen_random_uuid(),
            repeat('ب', 161), NULL, NULL,
            NULL, NULL, NULL
        );
        ASSERT false, 'access note > 160 chars must be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Valid full 13-arg creation.
    r := mobility.request_ride(
        customer, area, 'شارع الستين 5', area, 'التحرير 10', 'comfort', req_full,
        '  أمام مدخل البرج  ', 15.3547, 44.2066,
        'بجانب البنك', 15.3694, 44.1910
    );
    r_id := (r->>'id')::bigint;
    ASSERT r->>'pickupAccessNote' = 'أمام مدخل البرج', 'pickup access note trimmed';
    ASSERT (r->>'pickupLatitude')::double precision = 15.3547, 'pickup lat stored';
    ASSERT (r->>'dropoffLongitude')::double precision = 44.1910, 'dropoff lng stored';

    -- Idempotent replay succeeds with identical access note & pins.
    r_replay := mobility.request_ride(
        customer, area, 'شارع الستين 5', area, 'التحرير 10', 'comfort', req_full,
        'أمام مدخل البرج', 15.3547, 44.2066,
        'بجانب البنك', 15.3694, 44.1910
    );
    ASSERT (r_replay->>'id')::bigint = r_id, 'idempotent replay returns same ride';

    -- Replay with changed pin coordinates must conflict (23505).
    BEGIN
        PERFORM mobility.request_ride(
            customer, area, 'شارع الستين 5', area, 'التحرير 10', 'comfort', req_full,
            'أمام مدخل البرج', 15.3550, 44.2066,
            'بجانب البنك', 15.3694, 44.1910
        );
        ASSERT false, 'changed pin coords on replay must fail with 23505';
    EXCEPTION WHEN unique_violation THEN NULL; END;

    -- Legacy 6-arg and 7-arg overloads remain compatible.
    r := mobility.request_ride(customer, area, 'أ', area, 'ب', 'economy');
    ASSERT r->'pickupAccessNote' = 'null'::jsonb AND r->'pickupLatitude' = 'null'::jsonb, '6-arg null defaults';
    r := mobility.request_ride(customer, area, 'أ', area, 'ب', 'economy', req_leg7);
    ASSERT r->'dropoffAccessNote' = 'null'::jsonb AND r->'dropoffLongitude' = 'null'::jsonb, '7-arg null defaults';

    -- Unassigned Captain offer strictly hides all 6 access/pin fields.
    offers := mobility.captain_list_rides(captain);
    SELECT elem INTO offer FROM jsonb_array_elements(offers) elem WHERE (elem->>'id')::bigint = r_id;
    ASSERT offer IS NOT NULL, 'requested ride offered to eligible captain';
    ASSERT NOT (offer ? 'pickupAccessNote'), 'unassigned offer hides pickupAccessNote';
    ASSERT NOT (offer ? 'dropoffAccessNote'), 'unassigned offer hides dropoffAccessNote';
    ASSERT NOT (offer ? 'pickupLatitude'), 'unassigned offer hides pickupLatitude';
    ASSERT NOT (offer ? 'pickupLongitude'), 'unassigned offer hides pickupLongitude';
    ASSERT NOT (offer ? 'dropoffLatitude'), 'unassigned offer hides dropoffLatitude';
    ASSERT NOT (offer ? 'dropoffLongitude'), 'unassigned offer hides dropoffLongitude';

    -- After acceptance, assigned Captain receives full access details & pins.
    assigned := mobility.captain_transition_ride(captain, r_id, 1, 'accept');
    ASSERT assigned->>'pickupAccessNote' = 'أمام مدخل البرج', 'assigned captain sees pickupAccessNote';
    ASSERT (assigned->>'pickupLatitude')::double precision = 15.3547, 'assigned captain sees pickupLatitude';
    ASSERT (assigned->>'dropoffLongitude')::double precision = 44.1910, 'assigned captain sees dropoffLongitude';
END $$;
ROLLBACK;
