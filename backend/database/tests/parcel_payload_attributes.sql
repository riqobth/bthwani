-- Parcel payload attributes regression test (v200).
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (98901),(98902),(98903);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
    ('98901000-0000-4000-8000-000000000001', 98901),
    ('98902000-0000-4000-8000-000000000001', 98902),
    ('98903000-0000-4000-8000-000000000001', 98903);
INSERT INTO operators.operators(id,person_id,state) VALUES (98901,98901,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
    (98903, true, now() + interval '2 hours');
DO $$
DECLARE
    op_sub uuid := '98901000-0000-4000-8000-000000000001';
    cust_sub uuid := '98902000-0000-4000-8000-000000000001';
    cap_sub  uuid := '98903000-0000-4000-8000-000000000001';
    city_id bigint;
    area_id bigint;
    req_id uuid := '22300000-0000-4000-8000-000000000010';
    legacy_req_id uuid := '22300000-0000-4000-8000-000000000011';
    created jsonb;
    quoted jsonb;
    offers jsonb;
    offer jsonb;
    pid bigint;
BEGIN
    city_id := geography.create_city(op_sub, 'YE', 'Payload City 223');
    area_id := geography.create_service_area(op_sub, city_id, 'Payload Area 223');

    -- Invalid payload attributes are rejected with 22023.
    BEGIN
        PERFORM logistics.create_parcel_request(
            cust_sub, area_id, 'استلام', area_id, 'تسليم', 'مستلم', 'وصف',
            gen_random_uuid(), 'hazmat', 'small', 500, false
        );
        RAISE EXCEPTION 'expected invalid item_type rejection';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    BEGIN
        PERFORM logistics.create_parcel_request(
            cust_sub, area_id, 'استلام', area_id, 'تسليم', 'مستلم', 'وصف',
            gen_random_uuid(), 'documents', 'huge', 500, false
        );
        RAISE EXCEPTION 'expected invalid size_class rejection';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    BEGIN
        PERFORM logistics.create_parcel_request(
            cust_sub, area_id, 'استلام', area_id, 'تسليم', 'مستلم', 'وصف',
            gen_random_uuid(), 'documents', 'small', 0, false
        );
        RAISE EXCEPTION 'expected zero weight rejection';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    BEGIN
        PERFORM logistics.create_parcel_request(
            cust_sub, area_id, 'استلام', area_id, 'تسليم', 'مستلم', 'وصف',
            gen_random_uuid(), 'documents', 'small', 500001, false
        );
        RAISE EXCEPTION 'expected oversized weight rejection';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

    -- Create parcel with structured payload attributes.
    created := logistics.create_parcel_request(
        cust_sub, area_id, 'استلام خاص', area_id, 'تسليم خاص', 'مستلم خاص', 'جهاز حساس',
        req_id, 'electronics', 'medium', 2500, true
    );
    pid := (created->>'id')::bigint;
    IF created->>'itemType' <> 'electronics' OR created->>'sizeClass' <> 'medium'
       OR (created->>'weightGrams')::int <> 2500 OR (created->>'fragile')::boolean IS NOT TRUE THEN
        RAISE EXCEPTION 'unexpected parcel payload json: %', created;
    END IF;

    -- Exact idempotent replay succeeds.
    IF (logistics.create_parcel_request(
        cust_sub, area_id, 'استلام خاص', area_id, 'تسليم خاص', 'مستلم خاص', 'جهاز حساس',
        req_id, 'electronics', 'medium', 2500, true
    )->>'id')::bigint <> pid THEN
        RAISE EXCEPTION 'expected exact idempotent replay';
    END IF;

    -- Replaying same request_id with changed payload attributes fails with 23505.
    BEGIN
        PERFORM logistics.create_parcel_request(
            cust_sub, area_id, 'استلام خاص', area_id, 'تسليم خاص', 'مستلم خاص', 'جهاز حساس',
            req_id, 'electronics', 'large', 2500, true
        );
        RAISE EXCEPTION 'expected payload intent conflict';
    EXCEPTION WHEN unique_violation THEN NULL; END;

    BEGIN
        PERFORM logistics.create_parcel_request(
            cust_sub, area_id, 'استلام خاص', area_id, 'تسليم خاص', 'مستلم خاص', 'جهاز حساس',
            req_id, 'electronics', 'medium', 2500, false
        );
        RAISE EXCEPTION 'expected fragile intent conflict';
    EXCEPTION WHEN unique_violation THEN NULL; END;

    -- Legacy 8-arg signature still works and defaults fragile to false.
    created := logistics.create_parcel_request(
        cust_sub, area_id, 'استلام قديم', area_id, 'تسليم قديم', 'مستلم قديم', 'طرد قديم',
        legacy_req_id
    );
    IF created->>'itemType' IS NOT NULL OR created->>'sizeClass' IS NOT NULL
       OR created->>'weightGrams' IS NOT NULL OR (created->>'fragile')::boolean IS NOT FALSE THEN
        RAISE EXCEPTION 'unexpected legacy payload defaults: %', created;
    END IF;

    -- Quote and approve structured parcel, then check unassigned Captain offer projection.
    quoted := logistics.operator_update_parcel_expiry(pid, 1, 'quoted', 3000, 'YER', 'ملاحظة سرية', NULL);
    PERFORM logistics.approve_customer_parcel_quote(cust_sub, pid, (quoted->>'revision')::bigint);

    offers := logistics.captain_list_parcels(cap_sub);
    SELECT elem INTO offer FROM jsonb_array_elements(offers) elem WHERE (elem->>'id')::bigint = pid;
    IF offer IS NULL THEN
        RAISE EXCEPTION 'expected unassigned parcel offer';
    END IF;
    IF offer->>'itemType' <> 'electronics' OR offer->>'sizeClass' <> 'medium'
       OR (offer->>'weightGrams')::int <> 2500 OR (offer->>'fragile')::boolean IS NOT TRUE THEN
        RAISE EXCEPTION 'offer missing payload attributes: %', offer;
    END IF;
    IF offer ? 'recipientName' OR offer ? 'pickupAddress' OR offer ? 'dropoffAddress'
       OR offer ? 'parcelDescription' OR offer ? 'operatorNote' THEN
        RAISE EXCEPTION 'offer leaked private fields: %', offer;
    END IF;
END;
$$;
ROLLBACK;
