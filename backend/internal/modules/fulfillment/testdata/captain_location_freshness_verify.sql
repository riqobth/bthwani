BEGIN;

DO $$
DECLARE
    op_subject uuid := '00000000-0000-4000-8000-000000909771';
    op_person bigint := 909771;
    cap_subject uuid := '00000000-0000-4000-8000-000000909772';
    cap_person bigint := 909772;
    non_op_subject uuid := '00000000-0000-4000-8000-000000902003';
    res jsonb;
    list_res jsonb;
BEGIN
    INSERT INTO identity.people(id) VALUES (op_person), (cap_person)
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO identity.identity_links(provider_subject, person_id)
    VALUES (op_subject, op_person), (cap_subject, cap_person)
    ON CONFLICT (provider_subject) DO NOTHING;
    INSERT INTO operators.operators(id, person_id, state)
    VALUES (op_person, op_person, 'active')
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO fulfillment.captains(person_id, active, available_until, availability_revision)
    VALUES (cap_person, true, clock_timestamp() + interval '2 hours', 1)
    ON CONFLICT (person_id) DO UPDATE
    SET active = true, available_until = clock_timestamp() + interval '2 hours',
        last_heartbeat_at = NULL, last_heartbeat_lat = NULL, last_heartbeat_lng = NULL,
        stale_location_excluded = false, stale_location_alerted_at = NULL;

    -- Non-operator cannot list or evaluate stale Captains.
    IF fulfillment.list_stale_captains(non_op_subject, 15) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator list_stale_captains';
    END IF;
    IF fulfillment.evaluate_stale_captains(non_op_subject, 15) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator evaluate_stale_captains';
    END IF;

    -- Invalid coordinates rejected.
    IF fulfillment.record_captain_heartbeat(cap_subject, 91.0, 44.0) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for invalid latitude';
    END IF;

    -- Fresh Captain without heartbeat is flagged stale and excluded by evaluate.
    res := fulfillment.evaluate_stale_captains(op_subject, 15);
    IF (res->>'newlyExcludedCount')::integer < 1 THEN
        RAISE EXCEPTION 'expected stale captain to be newly excluded: %', res;
    END IF;

    -- Captain sees self-alert status without raw GPS leakage.
    res := fulfillment.get_captain_freshness_status(cap_subject, 15);
    IF (res->>'staleLocationExcluded')::boolean IS NOT TRUE
       OR (res->>'isStale')::boolean IS NOT TRUE
       OR (res->>'staleLocationAlertedAt') IS NULL THEN
        RAISE EXCEPTION 'expected captain to see stale exclusion alert: %', res;
    END IF;

    -- Operator list includes the excluded captain and does NOT expose raw coordinates.
    list_res := fulfillment.list_stale_captains(op_subject, 15);
    IF jsonb_typeof(list_res) IS DISTINCT FROM 'array'
       OR NOT EXISTS (SELECT FROM jsonb_array_elements(list_res) e
                      WHERE e->>'captainId' = cap_person::text AND e->>'staleLocationExcluded' = 'true')
       OR list_res::text LIKE '%lastHeartbeatLat%' OR list_res::text LIKE '%lastHeartbeatLng%' THEN
        RAISE EXCEPTION 'operator stale list must include the excluded captain without raw coordinates';
    END IF;

    -- Captain sends fresh heartbeat -> immediately clears stale exclusion and alert!
    res := fulfillment.record_captain_heartbeat(cap_subject, 15.3694, 44.1910);
    IF (res->>'staleLocationExcluded')::boolean IS NOT FALSE
       OR (res->>'isStale')::boolean IS NOT FALSE
       OR jsonb_typeof(res->'staleLocationAlertedAt') <> 'null' THEN
        RAISE EXCEPTION 'heartbeat must clear stale exclusion: %', res;
    END IF;
END;
$$;

ROLLBACK;
