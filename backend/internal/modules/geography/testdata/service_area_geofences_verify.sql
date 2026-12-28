-- Verify Decision #271: Geofence (circle/polygon) delivery zones and pricing.
-- All changes are rolled back at the end.
BEGIN;

INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (913001), (913002);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('00000000-0000-4000-8000-000000913001', 913001), -- operator
    ('00000000-0000-4000-8000-000000913002', 913002); -- non-operator
INSERT INTO operators.operators(id, person_id, state) OVERRIDING SYSTEM VALUE VALUES (913001, 913001, 'active');

INSERT INTO geography.cities(id, country_code, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES
    (913010, 'YE', 'Sanaa GF', true, 1, 913001),
    (913020, 'YE', 'Aden GF', true, 1, 913001);
INSERT INTO geography.service_areas(id, city_id, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES
    (913011, 913010, 'Sabeen GF', true, 1, 913001),
    (913021, 913020, 'Crater GF', true, 1, 913001);

DO $test$
DECLARE
    res jsonb;
    poly jsonb := '[{"lat":12.77,"lng":45.02},{"lat":12.77,"lng":45.05},{"lat":12.79,"lng":45.05},{"lat":12.79,"lng":45.02}]'::jsonb;
BEGIN
    -- Non-operator rejected
    res := geography.list_service_area_geofences('00000000-0000-4000-8000-000000913002');
    IF res <> '403'::jsonb THEN RAISE EXCEPTION 'Expected 403 for non-operator list, got %', res; END IF;
    res := geography.set_service_area_geofence('00000000-0000-4000-8000-000000913002', 913011, 'circle', 15.35, 44.20, 2000, NULL, 500, 'YER', NULL);
    IF res <> '403'::jsonb THEN RAISE EXCEPTION 'Expected 403 for non-operator set, got %', res; END IF;

    -- Invalid circle and polygon inputs rejected
    res := geography.set_service_area_geofence('00000000-0000-4000-8000-000000913001', 913011, 'circle', 15.35, 44.20, 10, NULL, 500, 'YER', NULL);
    IF res <> '400'::jsonb THEN RAISE EXCEPTION 'Expected 400 for small radius, got %', res; END IF;
    res := geography.set_service_area_geofence('00000000-0000-4000-8000-000000913001', 913021, 'polygon', NULL, NULL, NULL, '[{"lat":12.77,"lng":45.02},{"lat":12.77,"lng":45.02},{"lat":12.79,"lng":45.05}]'::jsonb, 700, 'YER', NULL);
    IF res <> '400'::jsonb THEN RAISE EXCEPTION 'Expected 400 for degenerate polygon, got %', res; END IF;

    -- Create circle geofence (Sabeen, Sanaa)
    res := geography.set_service_area_geofence('00000000-0000-4000-8000-000000913001', 913011, 'circle', 15.3547, 44.2067, 2500, NULL, 500, 'YER', NULL);
    IF res->>'geometryKind' <> 'circle' OR (res->>'baseFeeMinor')::bigint <> 500 OR res->>'revision' <> '1' THEN
        RAISE EXCEPTION 'Unexpected circle geofence result: %', res;
    END IF;

    -- Create polygon geofence (Crater, Aden)
    res := geography.set_service_area_geofence('00000000-0000-4000-8000-000000913001', 913021, 'polygon', NULL, NULL, NULL, poly, 750, 'YER', NULL);
    IF res->>'geometryKind' <> 'polygon' OR (res->>'baseFeeMinor')::bigint <> 750 OR res->>'revision' <> '1' THEN
        RAISE EXCEPTION 'Unexpected polygon geofence result: %', res;
    END IF;

    -- Resolve inside circle
    res := geography.resolve_delivery_zone(15.3550, 44.2070, 913010);
    IF NOT (res->>'matched')::boolean OR (res->'zones'->0->>'serviceAreaId')::bigint <> 913011 OR (res->'zones'->0->>'baseFeeMinor')::bigint <> 500 THEN
        RAISE EXCEPTION 'Expected match inside Sabeen circle, got %', res;
    END IF;

    -- Resolve outside circle
    res := geography.resolve_delivery_zone(15.5000, 44.5000, 913010);
    IF (res->>'matched')::boolean THEN
        RAISE EXCEPTION 'Expected no match outside Sabeen circle, got %', res;
    END IF;

    -- Resolve inside polygon
    res := geography.resolve_delivery_zone(12.78, 45.035, 913020);
    IF NOT (res->>'matched')::boolean OR (res->'zones'->0->>'serviceAreaId')::bigint <> 913021 OR (res->'zones'->0->>'baseFeeMinor')::bigint <> 750 THEN
        RAISE EXCEPTION 'Expected match inside Crater polygon, got %', res;
    END IF;

    -- Resolve outside polygon
    res := geography.resolve_delivery_zone(12.82, 45.035, 913020);
    IF (res->>'matched')::boolean THEN
        RAISE EXCEPTION 'Expected no match outside Crater polygon, got %', res;
    END IF;

    -- Update circle with correct revision, then test idempotent replay and stale conflict
    res := geography.set_service_area_geofence('00000000-0000-4000-8000-000000913001', 913011, 'circle', 15.3547, 44.2067, 3000, NULL, 600, 'YER', 1);
    IF res->>'revision' <> '2' OR (res->>'baseFeeMinor')::bigint <> 600 THEN
        RAISE EXCEPTION 'Expected rev 2 fee 600, got %', res;
    END IF;
    res := geography.set_service_area_geofence('00000000-0000-4000-8000-000000913001', 913011, 'circle', 15.3547, 44.2067, 3000, NULL, 600, 'YER', 1);
    IF res->>'revision' <> '2' THEN
        RAISE EXCEPTION 'Expected idempotent replay rev 2, got %', res;
    END IF;
    res := geography.set_service_area_geofence('00000000-0000-4000-8000-000000913001', 913011, 'circle', 15.3547, 44.2067, 3000, NULL, 999, 'YER', 1);
    IF res <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 for stale conflicting update, got %', res;
    END IF;

    -- Deactivating service area excludes it from resolution
    UPDATE geography.service_areas SET active = false WHERE id = 913021;
    res := geography.resolve_delivery_zone(12.78, 45.035, 913020);
    IF (res->>'matched')::boolean THEN
        RAISE EXCEPTION 'Deactivated area must not resolve: %', res;
    END IF;
END;
$test$;

ROLLBACK;
