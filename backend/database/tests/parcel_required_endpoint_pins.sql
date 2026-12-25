\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99501),(99502),(99503);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99501000-0000-4000-8000-000000000001',99501),
 ('99502000-0000-4000-8000-000000000001',99502),
 ('99503000-0000-4000-8000-000000000001',99503);
INSERT INTO operators.operators(id,person_id,state) VALUES (99503,99503,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (99502,true,now()+interval '1 hour');

DO $$
#variable_conflict use_variable
DECLARE
    customer uuid := '99501000-0000-4000-8000-000000000001';
    captain  uuid := '99502000-0000-4000-8000-000000000001';
    op       uuid := '99503000-0000-4000-8000-000000000001';
    req_full uuid := gen_random_uuid();
    req_missing uuid := gen_random_uuid();
    req_zero uuid := gen_random_uuid();
    city bigint;
    area bigint;
    p jsonb;
    p_replay jsonb;
    p_id bigint;
    offers jsonb;
    offer jsonb;
    assigned jsonb;
BEGIN
    ASSERT has_function_privilege('scope_runtime',
        'logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text,uuid,text,text,integer,boolean,text,double precision,double precision,text,double precision,double precision)',
        'EXECUTE'), 'runtime may invoke the required-pin writer';
    ASSERT NOT has_table_privilege('scope_runtime', 'logistics.parcel_requests', 'INSERT,UPDATE,DELETE'),
        'runtime cannot bypass the writer';
    city := geography.create_city(op, 'YE', 'مدينة الدبابيس');
    area := geography.create_service_area(op, city, 'منطقة الدبابيس');

    -- Half-pair pickup coordinates rejected.
    BEGIN
        PERFORM logistics.create_parcel_request(
            customer, area, 'حي حدة', area, 'التحرير', 'أحمد', 'طرد', gen_random_uuid(),
            'electronics', 'medium', 1200, true,
            'البوابة الشمالية', 15.3547, NULL,
            'الدور الثاني', 15.3694, 44.1910
        );
        ASSERT false, 'half-pair pickup coords must be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Out-of-range dropoff longitude rejected.
    BEGIN
        PERFORM logistics.create_parcel_request(
            customer, area, 'حي حدة', area, 'التحرير', 'أحمد', 'طرد', gen_random_uuid(),
            NULL, NULL, NULL, false,
            NULL, 15.3547, 44.2066,
            'مكتب 5', 15.3694, 181.0
        );
        ASSERT false, 'out-of-range longitude must be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Overlong access note rejected.
    BEGIN
        PERFORM logistics.create_parcel_request(
            customer, area, 'حي حدة', area, 'التحرير', 'أحمد', 'طرد', gen_random_uuid(),
            NULL, NULL, NULL, false,
            repeat('أ', 161), 15.3547, 44.2066,
            NULL, 15.3694, 44.1910
        );
        ASSERT false, 'access note > 160 chars must be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Neither missing pair can create a new request or a durable row.
    BEGIN
        PERFORM logistics.create_parcel_request(
            customer, area, 'حي حدة', area, 'التحرير', 'أحمد', 'طرد', req_missing,
            NULL, NULL, NULL, false,
            NULL, NULL, NULL, NULL, NULL, NULL
        );
        ASSERT false, 'missing pickup pin must be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    ASSERT NOT EXISTS (SELECT FROM logistics.parcel_requests WHERE request_id = req_missing),
        'missing pin rejection has no durable effect';

    BEGIN
        PERFORM logistics.create_parcel_request(
            customer, area, 'حي حدة', area, 'التحرير', 'أحمد', 'طرد', gen_random_uuid(),
            NULL, NULL, NULL, false,
            NULL, 15.3547, 44.2066, NULL, NULL, NULL
        );
        ASSERT false, 'missing dropoff pin must be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Zero coordinates are valid when explicitly supplied as both pairs.
    EXECUTE 'SET LOCAL ROLE scope_runtime';
    p := logistics.create_parcel_request(
        customer, area, 'عنوان عند الصفر', area, 'وجهة عند الصفر', 'أحمد', 'طرد', req_zero,
        NULL, NULL, NULL, false, NULL, 0, 0, NULL, 0, 0
    );
    EXECUTE 'RESET ROLE';
    ASSERT (p->>'pickupLatitude')::double precision = 0
       AND (p->>'dropoffLongitude')::double precision = 0, 'explicit zero coordinates are valid';

    -- Valid full 18-arg creation.
    p := logistics.create_parcel_request(
        customer, area, 'شارع حدة 12', area, 'حي التحرير 8', 'خالد', 'جهاز لوحي', req_full,
        'electronics', 'small', 950, true,
        '  البوابة الشمالية - الدور الأول  ', 15.3547, 44.2066,
        'مقابل الصيدلية - شقة 4', 15.3694, 44.1910
    );
    p_id := (p->>'id')::bigint;
    ASSERT p->>'pickupAccessNote' = 'البوابة الشمالية - الدور الأول', 'pickup access note trimmed';
    ASSERT (p->>'pickupLatitude')::double precision = 15.3547, 'pickup lat stored';
    ASSERT (p->>'pickupLongitude')::double precision = 44.2066, 'pickup lng stored';
    ASSERT p->>'dropoffAccessNote' = 'مقابل الصيدلية - شقة 4', 'dropoff access note stored';
    ASSERT (p->>'dropoffLatitude')::double precision = 15.3694, 'dropoff lat stored';
    ASSERT (p->>'dropoffLongitude')::double precision = 44.1910, 'dropoff lng stored';

    BEGIN
        PERFORM logistics.create_parcel_request(
            customer, area, 'شارع حدة 12', area, 'حي التحرير 8', 'خالد', 'جهاز لوحي', req_full,
            'electronics', 'small', 950, true,
            'البوابة الشمالية - الدور الأول', NULL, 44.2066,
            'مقابل الصيدلية - شقة 4', 15.3694, 44.1910
        );
        ASSERT false, 'invalid pins on an existing request must fail validation';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Idempotent replay succeeds with identical access note & pins.
    p_replay := logistics.create_parcel_request(
        customer, area, 'شارع حدة 12', area, 'حي التحرير 8', 'خالد', 'جهاز لوحي', req_full,
        'electronics', 'small', 950, true,
        'البوابة الشمالية - الدور الأول', 15.3547, 44.2066,
        'مقابل الصيدلية - شقة 4', 15.3694, 44.1910
    );
    ASSERT (p_replay->>'id')::bigint = p_id, 'idempotent replay returns same parcel';

    -- Replay with changed pin coordinates must conflict (23505).
    BEGIN
        PERFORM logistics.create_parcel_request(
            customer, area, 'شارع حدة 12', area, 'حي التحرير 8', 'خالد', 'جهاز لوحي', req_full,
            'electronics', 'small', 950, true,
            'البوابة الشمالية - الدور الأول', 15.3550, 44.2066,
            'مقابل الصيدلية - شقة 4', 15.3694, 44.1910
        );
        ASSERT false, 'changed pin coords on replay must fail with 23505';
    EXCEPTION WHEN unique_violation THEN NULL; END;

    -- Replay with changed access note must conflict (23505).
    BEGIN
        PERFORM logistics.create_parcel_request(
            customer, area, 'شارع حدة 12', area, 'حي التحرير 8', 'خالد', 'جهاز لوحي', req_full,
            'electronics', 'small', 950, true,
            'البوابة الجنوبية', 15.3547, 44.2066,
            'مقابل الصيدلية - شقة 4', 15.3694, 44.1910
        );
        ASSERT false, 'changed access note on replay must fail with 23505';
    EXCEPTION WHEN unique_violation THEN NULL; END;

    -- Historical write overloads cannot remain as a bypass around required pins.
    ASSERT to_regprocedure('logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text)') IS NULL,
        '7-argument write overload removed';
    ASSERT to_regprocedure('logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text,uuid)') IS NULL,
        '8-argument write overload removed';
    ASSERT to_regprocedure('logistics.create_parcel_request(uuid,bigint,text,bigint,text,text,text,uuid,text,text,integer,boolean)') IS NULL,
        '12-argument write overload removed';

    -- Quote and approve full parcel, then verify unassigned Captain offer hides access details & pins.
    p := logistics.operator_update_parcel_expiry(p_id, 1, 'quoted', 2500, 'YER', 'مراجعة', clock_timestamp() + interval '1 hour');
    p := logistics.approve_customer_parcel_quote(customer, p_id, 2);
    offers := logistics.captain_list_parcels(captain);
    SELECT elem INTO offer FROM jsonb_array_elements(offers) elem WHERE (elem->>'id')::bigint = p_id;
    ASSERT offer IS NOT NULL, 'quoted approved parcel offered to eligible captain';
    ASSERT NOT (offer ? 'pickupAccessNote'), 'unassigned offer hides pickupAccessNote';
    ASSERT NOT (offer ? 'dropoffAccessNote'), 'unassigned offer hides dropoffAccessNote';
    ASSERT NOT (offer ? 'pickupLatitude'), 'unassigned offer hides pickupLatitude';
    ASSERT NOT (offer ? 'pickupLongitude'), 'unassigned offer hides pickupLongitude';
    ASSERT NOT (offer ? 'dropoffLatitude'), 'unassigned offer hides dropoffLatitude';
    ASSERT NOT (offer ? 'dropoffLongitude'), 'unassigned offer hides dropoffLongitude';

    -- After acceptance, assigned Captain receives full access details & pins.
    assigned := logistics.captain_transition_parcel(captain, p_id, 3, 'accept');
    ASSERT assigned->>'pickupAccessNote' = 'البوابة الشمالية - الدور الأول', 'assigned captain sees pickupAccessNote';
    ASSERT (assigned->>'pickupLatitude')::double precision = 15.3547, 'assigned captain sees pickupLatitude';
    ASSERT (assigned->>'dropoffLongitude')::double precision = 44.1910, 'assigned captain sees dropoffLongitude';

    SELECT elem INTO offer FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) elem WHERE (elem->>'id')::bigint = p_id;
    ASSERT offer->>'dropoffAccessNote' = 'مقابل الصيدلية - شقة 4', 'assigned captain list shows dropoffAccessNote';
    ASSERT (offer->>'dropoffLatitude')::double precision = 15.3694, 'assigned captain list shows dropoffLatitude';

    -- Simulate a historical row: nullable coordinates survive authorized role readback.
    UPDATE logistics.parcel_requests
       SET pickup_latitude = NULL, pickup_longitude = NULL,
           dropoff_latitude = NULL, dropoff_longitude = NULL
     WHERE id = p_id;
    SELECT elem INTO offer FROM jsonb_array_elements(logistics.list_customer_parcels(customer)) elem
     WHERE (elem->>'id')::bigint = p_id;
    ASSERT offer->'pickupLatitude' = 'null'::jsonb AND offer->'dropoffLongitude' = 'null'::jsonb,
        'historical nullable pins remain readable by the customer';
    SELECT elem INTO offer FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) elem
     WHERE (elem->>'id')::bigint = p_id;
    ASSERT offer->'pickupLongitude' = 'null'::jsonb AND offer->'dropoffLatitude' = 'null'::jsonb,
        'historical nullable pins remain readable by the assigned captain';
    SELECT elem INTO offer FROM jsonb_array_elements(logistics.operator_list_parcels()) elem
     WHERE (elem->>'id')::bigint = p_id;
    ASSERT offer->'pickupLatitude' = 'null'::jsonb AND offer->'dropoffLatitude' = 'null'::jsonb,
        'historical nullable pins remain readable by the operator';
END $$;
ROLLBACK;
