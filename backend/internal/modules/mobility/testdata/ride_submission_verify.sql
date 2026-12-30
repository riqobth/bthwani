BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (916001), (916002);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('00000000-0000-4000-8000-000000916002', 916002);
INSERT INTO geography.cities(id, country_code, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES
    (916010, 'YE', 'Ride verification', true, 1, 916001);
INSERT INTO geography.service_areas(id, city_id, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES
    (916011, 916010, 'Ride area', true, 1, 916001);

SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE
    original jsonb;
    replay jsonb;
BEGIN
    BEGIN
        PERFORM mobility.request_ride('00000000-0000-4000-8000-000000916002', 916011, 'A', 916011, 'B', 'economy', NULL, NULL, NULL, NULL, NULL, NULL, NULL);
        RAISE EXCEPTION 'missing request ID was accepted';
    EXCEPTION WHEN not_null_violation THEN NULL;
    END;
    BEGIN
        PERFORM mobility.request_ride('00000000-0000-4000-8000-000000916002', 916011, 'A', 916011, 'B', 'economy', '00000000-0000-0000-0000-000000000000', NULL, NULL, NULL, NULL, NULL, NULL);
        RAISE EXCEPTION 'zero request ID was accepted';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM mobility.request_ride('00000000-0000-4000-8000-000000916002', 916011, 'A', 916011, 'B', 'economy', '00000000-0000-4000-8000-000000916005', NULL, 15, 44, NULL, 15.01, 44.01, 916011, 'StopPrivate', NULL, NULL, NULL);
        RAISE EXCEPTION 'stop without route coordinates was accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    original := mobility.request_ride('00000000-0000-4000-8000-000000916002', 916011, 'A', 916011, 'B', 'economy', '00000000-0000-4000-8000-000000916003', NULL, 15, 44, NULL, 15.01, 44.01, 916011, 'StopPrivate', 'Gate 2', 15.005, 44.02);
    replay := mobility.request_ride('00000000-0000-4000-8000-000000916002', 916011, 'A', 916011, 'B', 'economy', '00000000-0000-4000-8000-000000916003', NULL, 15, 44, NULL, 15.01, 44.01, 916011, 'StopPrivate', 'Gate 2', 15.005, 44.02);
    IF original IS NULL OR original IS DISTINCT FROM replay OR original->'intermediateStop'->>'address' IS DISTINCT FROM 'StopPrivate' OR
       original->'intermediateStop'->>'accessNote' IS DISTINCT FROM 'Gate 2' THEN
        RAISE EXCEPTION 'ride route replay or authorized stop readback failed: %, %', original, replay;
    END IF;
    BEGIN
        PERFORM mobility.request_ride('00000000-0000-4000-8000-000000916002', 916011, 'A', 916011, 'B', 'economy', '00000000-0000-4000-8000-000000916003', NULL, 15, 44, NULL, 15.01, 44.01, 916011, 'OtherStop', 'Gate 2', 15.005, 44.02);
        RAISE EXCEPTION 'changed intermediate route reused request ID';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        PERFORM mobility.request_ride('00000000-0000-4000-8000-000000916002', 916011, 'changed', 916011, 'B', 'economy', '00000000-0000-4000-8000-000000916003', NULL, NULL, NULL, NULL, NULL, NULL);
        RAISE EXCEPTION 'conflicting intent was accepted';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    IF mobility.request_ride('00000000-0000-4000-8000-000000916099', 916011, 'A', 916011, 'B', 'economy', '00000000-0000-4000-8000-000000916003', NULL, NULL, NULL, NULL, NULL, NULL) IS NOT NULL THEN
        RAISE EXCEPTION 'unlinked subject was accepted';
    END IF;
END;
$test$;
COMMIT;
