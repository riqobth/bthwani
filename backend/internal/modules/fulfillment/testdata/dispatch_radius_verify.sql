BEGIN;

INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (909551), (909552), (909553), (909554), (909555)
ON CONFLICT (id) DO NOTHING;
INSERT INTO identity.identity_links(provider_subject, person_id)
VALUES ('00000000-0000-4000-8000-000000909551', 909551)
ON CONFLICT (provider_subject) DO NOTHING;
INSERT INTO operators.operators(id, person_id, state) OVERRIDING SYSTEM VALUE
VALUES (909551, 909551, 'active')
ON CONFLICT (id) DO NOTHING;
INSERT INTO geography.cities(id, country_code, name, active, revision, created_by) OVERRIDING SYSTEM VALUE
VALUES (909559, 'YE', 'Sanaa', true, 1, 909551)
ON CONFLICT (id) DO NOTHING;
INSERT INTO geography.service_areas(id, city_id, name, active, revision, created_by) OVERRIDING SYSTEM VALUE
VALUES (909559, 909559, 'Sabeen', true, 1, 909551)
ON CONFLICT (id) DO NOTHING;

SET session_replication_role = replica;
INSERT INTO commerce.orders(
    id, request_id, customer_person_id, store_id, status, currency, total_minor, revision,
    handover_method, delivery_source, delivery_service_area_id, delivery_city_name, delivery_service_area_name,
    delivery_address, recipient_name
) OVERRIDING SYSTEM VALUE VALUES (
    909559, '00000000-0000-4000-8000-000000909559', 909555, 902002, 'ready', 'YER', 1000, 1,
    'delivery', 'bthwani', 909559, 'Sanaa', 'Sabeen', 'Ring Addr', 'Cust'
) ON CONFLICT (id) DO NOTHING;
INSERT INTO fulfillment.deliveries(order_id, stage, offer_expires_at, assignment_fenced)
VALUES (909559, 'offered', clock_timestamp() + interval '30 minutes', true)
ON CONFLICT (order_id) DO UPDATE
SET stage = 'offered', captain_id = NULL, offer_expires_at = clock_timestamp() + interval '30 minutes',
    assignment_fenced = true, handoff_code = NULL, target_captain_id = NULL;
SET session_replication_role = origin;

DO $$
DECLARE
    op_subject uuid := '00000000-0000-4000-8000-000000909551';
    near_cap bigint := 909552;
    far_cap bigint := 909553;
    stale_cap bigint := 909554;
    non_op_subject uuid := '00000000-0000-4000-8000-000000902003';
    test_order bigint := 909559;
    res jsonb;
BEGIN
    -- Near captain (~1.1 km), far captain (~3.3 km), stale captain (~0.5 km but excluded).
    INSERT INTO fulfillment.captains(person_id, active, available_until, availability_revision, last_heartbeat_at, last_heartbeat_lat, last_heartbeat_lng, stale_location_excluded)
    VALUES
        (near_cap, true, clock_timestamp() + interval '2 hours', 1, clock_timestamp(), 15.3794, 44.1910, false),
        (far_cap, true, clock_timestamp() + interval '2 hours', 1, clock_timestamp(), 15.3994, 44.1910, false),
        (stale_cap, true, clock_timestamp() + interval '2 hours', 1, clock_timestamp() - interval '1 hour', 15.3740, 44.1910, true)
    ON CONFLICT (person_id) DO UPDATE
    SET active = true, available_until = clock_timestamp() + interval '2 hours',
        last_heartbeat_at = EXCLUDED.last_heartbeat_at,
        last_heartbeat_lat = EXCLUDED.last_heartbeat_lat,
        last_heartbeat_lng = EXCLUDED.last_heartbeat_lng,
        stale_location_excluded = EXCLUDED.stale_location_excluded;

    IF fulfillment.expand_dispatch_radius(non_op_subject, test_order, 15.3694, 44.1910, 2000, 1500, 5000) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator expand';
    END IF;

    -- Step 0 (2000m): only near_cap matches (stale_cap excluded, far_cap too far).
    res := fulfillment.expand_dispatch_radius(op_subject, test_order, 15.3694, 44.1910, 2000, 1500, 5000);
    IF (res->>'currentRadiusMeters')::integer <> 2000
       OR (res->>'expansionStep')::integer <> 0
       OR (res->>'matchedCaptainCount')::integer <> 1 THEN
        RAISE EXCEPTION 'unexpected step 0 result: %', res;
    END IF;

    -- Verify raw coordinates are NOT leaked.
    IF res::text LIKE '%lastHeartbeatLat%' OR res::text LIKE '%originLatitude%' THEN
        RAISE EXCEPTION 'dispatch radius response leaked raw coordinates';
    END IF;

    -- Step 1 (3500m): both near_cap and far_cap match; stale_cap stays excluded.
    res := fulfillment.expand_dispatch_radius(op_subject, test_order, 15.3694, 44.1910, 2000, 1500, 5000);
    IF (res->>'currentRadiusMeters')::integer <> 3500
       OR (res->>'expansionStep')::integer <> 1
       OR (res->>'matchedCaptainCount')::integer <> 2 THEN
        RAISE EXCEPTION 'unexpected step 1 result: %', res;
    END IF;

    -- Step 2 (5000m = max).
    res := fulfillment.expand_dispatch_radius(op_subject, test_order, 15.3694, 44.1910, 2000, 1500, 5000);
    IF (res->>'currentRadiusMeters')::integer <> 5000 OR (res->>'atMaxRadius')::boolean IS NOT TRUE THEN
        RAISE EXCEPTION 'unexpected max step result: %', res;
    END IF;

    -- Further expansion returns 409.
    IF fulfillment.expand_dispatch_radius(op_subject, test_order, 15.3694, 44.1910, 2000, 1500, 5000) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 beyond max radius';
    END IF;
END;
$$;

ROLLBACK;
