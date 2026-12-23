-- Parcel delivery exceptions and return lifecycle regression test.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (98701),(98702),(98703),(98704);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
    ('98701000-0000-4000-8000-000000000001', 98701),
    ('98702000-0000-4000-8000-000000000001', 98702),
    ('98703000-0000-4000-8000-000000000001', 98703),
    ('98704000-0000-4000-8000-000000000001', 98704);
INSERT INTO operators.operators(id,person_id,state) VALUES (98701,98701,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
    (98703, true, now() + interval '2 hours'),
    (98704, true, now() + interval '2 hours');
DO $$
DECLARE
    op_sub uuid := '98701000-0000-4000-8000-000000000001';
    cust_sub uuid := '98702000-0000-4000-8000-000000000001';
    cap_sub uuid := '98703000-0000-4000-8000-000000000001';
    other_cap_sub uuid := '98704000-0000-4000-8000-000000000001';
    city_id bigint;
    area_a bigint;
    p jsonb;
    pid bigint;
    rev bigint;
    old_code text;
    new_code text;
    hist jsonb;
    err text;
BEGIN
    city_id := geography.create_city(op_sub, 'YE', 'Exception City');
    area_a := geography.create_service_area(op_sub, city_id, 'Area E1');

    p := logistics.create_parcel_request(cust_sub, area_a, 'Pickup 1', area_a, 'Drop 1', 'Ali', 'Box', gen_random_uuid());
    pid := (p->>'id')::bigint;
    rev := (p->>'revision')::bigint;
    p := logistics.operator_update_parcel(pid, rev, 'quoted', 1500, 'YER', 'quoted');
    rev := (p->>'revision')::bigint;
    p := logistics.approve_customer_parcel_quote(cust_sub, pid, rev);
    rev := (p->>'revision')::bigint;
    p := logistics.captain_transition_parcel(cap_sub, pid, rev, 'accept');
    rev := (p->>'revision')::bigint;
    p := logistics.captain_transition_parcel(cap_sub, pid, rev, 'pickup');
    rev := (p->>'revision')::bigint;

    SELECT handoff_code INTO old_code FROM logistics.parcel_requests WHERE id = pid;
    ASSERT old_code IS NOT NULL AND old_code ~ '^[0-9a-f]{8}$';

    -- Foreign captain cannot report exception
    err := NULL;
    BEGIN
        PERFORM logistics.captain_report_parcel_exception(other_cap_sub, pid, rev, 'recipient_unavailable', 'no answer');
    EXCEPTION WHEN invalid_parameter_value THEN
        err := SQLSTATE;
    END;
    ASSERT err = '22023', 'foreign captain must be rejected';

    -- Invalid reason rejected
    err := NULL;
    BEGIN
        PERFORM logistics.captain_report_parcel_exception(cap_sub, pid, rev, 'bogus', '');
    EXCEPTION WHEN invalid_parameter_value THEN
        err := SQLSTATE;
    END;
    ASSERT err = '22023', 'invalid reason must be rejected';

    -- Report exception clears handoff_code and increments exception_count
    p := logistics.captain_report_parcel_exception(cap_sub, pid, rev, 'recipient_unavailable', 'Door closed');
    ASSERT p->>'status' = 'exception';
    ASSERT p->>'exceptionReason' = 'recipient_unavailable';
    ASSERT p->>'exceptionNote' = 'Door closed';
    ASSERT (p->>'exceptionCount')::int = 1;
    ASSERT p->>'exceptionAt' IS NOT NULL;
    rev := (p->>'revision')::bigint;
    ASSERT (SELECT handoff_code FROM logistics.parcel_requests WHERE id = pid) IS NULL;

    -- Exception parcel stays in active history
    hist := logistics.customer_parcel_history(cust_sub, NULL, NULL);
    ASSERT jsonb_array_length(hist->'active') = 1;
    ASSERT jsonb_array_length(hist->'items') = 0;

    -- Old handoff code cannot confirm delivery during exception
    err := NULL;
    BEGIN
        PERFORM logistics.confirm_customer_parcel_delivery(cust_sub, pid, rev, old_code);
    EXCEPTION WHEN serialization_failure THEN
        err := SQLSTATE;
    END;
    ASSERT err = '40001', 'stale handoff cannot confirm during exception';

    -- Stale revision cannot retry
    err := NULL;
    BEGIN
        PERFORM logistics.captain_transition_parcel(cap_sub, pid, rev - 1, 'retry_delivery');
    EXCEPTION WHEN serialization_failure THEN
        err := SQLSTATE;
    END;
    ASSERT err = '40001', 'stale revision must conflict';

    -- Retry delivery rotates a fresh handoff code and keeps exception history
    p := logistics.captain_transition_parcel(cap_sub, pid, rev, 'retry_delivery');
    ASSERT p->>'status' = 'in_transit';
    ASSERT (p->>'exceptionCount')::int = 1;
    rev := (p->>'revision')::bigint;
    SELECT handoff_code INTO new_code FROM logistics.parcel_requests WHERE id = pid;
    ASSERT new_code IS NOT NULL AND new_code ~ '^[0-9a-f]{8}$';

    -- Second exception and mark returned
    p := logistics.captain_report_parcel_exception(cap_sub, pid, rev, 'recipient_refused', 'Refused at gate');
    ASSERT (p->>'exceptionCount')::int = 2;
    ASSERT p->>'exceptionReason' = 'recipient_refused';
    rev := (p->>'revision')::bigint;

    p := logistics.captain_transition_parcel(cap_sub, pid, rev, 'mark_returned');
    ASSERT p->>'status' = 'returned';
    ASSERT (p->>'exceptionCount')::int = 2;
    ASSERT (SELECT handoff_code FROM logistics.parcel_requests WHERE id = pid) IS NULL;

    -- Returned parcel moves to Customer history
    hist := logistics.customer_parcel_history(cust_sub, NULL, NULL);
    ASSERT jsonb_array_length(hist->'active') = 0;
    ASSERT jsonb_array_length(hist->'items') = 1;
    ASSERT hist->'items'->0->>'status' = 'returned';
END;
$$;
ROLLBACK;
