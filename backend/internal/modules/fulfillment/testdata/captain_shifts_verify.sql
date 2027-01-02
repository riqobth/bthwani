BEGIN;

DO $$
DECLARE
    op_subject uuid := '00000000-0000-4000-8000-000000909661';
    op_person bigint := 909661;
    cap_subject uuid := '00000000-0000-4000-8000-000000909662';
    cap_person bigint := 909662;
    non_op_subject uuid := '00000000-0000-4000-8000-000000902003';
    t_start timestamp with time zone := clock_timestamp() - interval '1 hour';
    t_end timestamp with time zone := clock_timestamp() + interval '8 hours';
    res jsonb;
    shift_id bigint;
BEGIN
    INSERT INTO identity.people(id) VALUES (op_person), (cap_person)
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO identity.identity_links(provider_subject, person_id)
    VALUES (op_subject, op_person), (cap_subject, cap_person)
    ON CONFLICT (provider_subject) DO NOTHING;
    INSERT INTO operators.operators(id, person_id, state)
    VALUES (op_person, op_person, 'active')
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO fulfillment.captains(person_id, active, availability_revision)
    VALUES (cap_person, true, 1)
    ON CONFLICT (person_id) DO UPDATE SET active = true;

    PERFORM public.prepare_test_captain(cap_person,'delivery');

    -- Non-operator cannot schedule shifts.
    IF fulfillment.schedule_captain_shift(non_op_subject, cap_person, t_start, t_end, 'no') <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator schedule';
    END IF;

    -- Shift > 16 hours rejected.
    IF fulfillment.schedule_captain_shift(op_subject, cap_person, t_start, t_start + interval '17 hours', 'too long') <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for >16h shift';
    END IF;

    -- Schedule valid shift.
    res := fulfillment.schedule_captain_shift(op_subject, cap_person, t_start, t_end, 'وردية صباحية');
    IF (res->>'state') <> 'scheduled' OR (res->>'revision')::integer <> 1 THEN
        RAISE EXCEPTION 'unexpected shift schedule result: %', res;
    END IF;
    shift_id := (res->>'id')::bigint;
    IF fulfillment.captain_shift_allows_assignment(cap_person)
       OR fulfillment.set_availability(cap_subject, 1, 60) <> -1 THEN
        RAISE EXCEPTION 'scheduled shift allowed availability before start';
    END IF;

    -- Overlapping shift rejected with 409.
    IF fulfillment.schedule_captain_shift(op_subject, cap_person, t_start + interval '2 hours', t_end + interval '1 hour', 'overlap') <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 for overlapping shift';
    END IF;

    -- Unauthorized subject cannot transition another Captain's shift.
    IF fulfillment.transition_captain_shift(non_op_subject, shift_id, 1, 'start') <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-owner transition';
    END IF;

    -- Captain starts own shift -> syncs availability window.
    res := fulfillment.transition_captain_shift(cap_subject, shift_id, 1, 'start');
    IF (res->>'state') <> 'active' OR (res->>'revision')::integer <> 2 THEN
        RAISE EXCEPTION 'expected active shift after start: %', res;
    END IF;
    IF NOT fulfillment.captain_shift_allows_assignment(cap_person)
       OR fulfillment.set_availability(cap_subject, 2, 1440) <> 3
       OR (SELECT available_until FROM fulfillment.captains WHERE person_id=cap_person) > t_end THEN
        RAISE EXCEPTION 'active shift did not constrain availability';
    END IF;

    -- Stale revision returns 409.
    IF fulfillment.transition_captain_shift(cap_subject, shift_id, 1, 'complete') <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 for stale revision';
    END IF;

    -- Complete shift.
    res := fulfillment.transition_captain_shift(cap_subject, shift_id, 2, 'complete');
    IF (res->>'state') <> 'completed' OR (res->>'revision')::integer <> 3 THEN
        RAISE EXCEPTION 'expected completed shift: %', res;
    END IF;
    IF fulfillment.captain_shift_allows_assignment(cap_person)
       OR (SELECT available_until FROM fulfillment.captains WHERE person_id=cap_person) IS NOT NULL THEN
        RAISE EXCEPTION 'completed shift retained eligibility';
    END IF;
    res := fulfillment.schedule_captain_shift(op_subject, cap_person, t_end, t_end + interval '1 hour', 'future');
    IF fulfillment.transition_captain_shift(cap_subject, (res->>'id')::bigint, 1, 'start') <> '409'::jsonb THEN
        RAISE EXCEPTION 'future shift started early';
    END IF;
END;
$$;

ROLLBACK;
