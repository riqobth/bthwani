-- Operator parcel exception resolution regression test.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (98801),(98802),(98803);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
    ('98801000-0000-4000-8000-000000000001', 98801),
    ('98802000-0000-4000-8000-000000000001', 98802),
    ('98803000-0000-4000-8000-000000000001', 98803);
INSERT INTO operators.operators(id,person_id,state) VALUES (98801,98801,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
    (98803, true, now() + interval '2 hours');
DO $$
DECLARE
    op_sub uuid := '98801000-0000-4000-8000-000000000001';
    cust_sub uuid := '98802000-0000-4000-8000-000000000001';
    cap_sub uuid := '98803000-0000-4000-8000-000000000001';
    city_id bigint;
    area_a bigint;
    p jsonb;
    pid bigint;
    rev bigint;
    pid2 bigint;
    rev2 bigint;
    hist jsonb;
    err text;
BEGIN
    city_id := geography.create_city(op_sub, 'YE', 'Op Exception City');
    area_a := geography.create_service_area(op_sub, city_id, 'Area OE1');

    -- Missing parcel returns NULL
    ASSERT logistics.operator_resolve_parcel_exception(999999999, 1, 'returned', 'missing') IS NULL;

    -- Invalid target status rejected
    err := NULL;
    BEGIN
        PERFORM logistics.operator_resolve_parcel_exception(999999999, 1, 'delivered', '');
    EXCEPTION WHEN invalid_parameter_value THEN
        err := SQLSTATE;
    END;
    ASSERT err = '22023', 'invalid status must be rejected';

    -- Control char in note rejected
    err := NULL;
    BEGIN
        PERFORM logistics.operator_resolve_parcel_exception(999999999, 1, 'cancelled', E'bad\nnote');
    EXCEPTION WHEN invalid_parameter_value THEN
        err := SQLSTATE;
    END;
    ASSERT err = '22023', 'control char note must be rejected';

    -- Parcel 1: cannot resolve while in_transit, then resolve as returned after exception
    p := logistics.create_parcel_request(cust_sub, area_a, 'P1', area_a, 'D1', 'Omar', 'Docs', gen_random_uuid());
    pid := (p->>'id')::bigint;
    rev := (p->>'revision')::bigint;
    p := logistics.operator_update_parcel(pid, rev, 'quoted', 1200, 'YER', 'quoted');
    rev := (p->>'revision')::bigint;
    p := logistics.approve_customer_parcel_quote(cust_sub, pid, rev);
    rev := (p->>'revision')::bigint;
    p := logistics.captain_transition_parcel(cap_sub, pid, rev, 'accept');
    rev := (p->>'revision')::bigint;
    p := logistics.captain_transition_parcel(cap_sub, pid, rev, 'pickup');
    rev := (p->>'revision')::bigint;

    err := NULL;
    BEGIN
        PERFORM logistics.operator_resolve_parcel_exception(pid, rev, 'returned', 'too early');
    EXCEPTION WHEN serialization_failure THEN
        err := SQLSTATE;
    END;
    ASSERT err = '40001', 'in_transit parcel must reject exception resolution';

    p := logistics.captain_report_parcel_exception(cap_sub, pid, rev, 'damaged', 'Box torn');
    rev := (p->>'revision')::bigint;

    -- Stale revision rejected
    err := NULL;
    BEGIN
        PERFORM logistics.operator_resolve_parcel_exception(pid, rev - 1, 'returned', 'stale');
    EXCEPTION WHEN serialization_failure THEN
        err := SQLSTATE;
    END;
    ASSERT err = '40001', 'stale revision must conflict';

    -- Valid resolution to returned preserves exception audit fields and captain
    p := logistics.operator_resolve_parcel_exception(pid, rev, 'returned', 'Returned via hub');
    ASSERT p->>'status' = 'returned';
    ASSERT (p->>'revision')::bigint = rev + 1;
    ASSERT (p->>'captainPersonId')::bigint = 98803;
    ASSERT p->>'exceptionReason' = 'damaged';
    ASSERT p->>'exceptionNote' = 'Box torn';
    ASSERT (p->>'exceptionCount')::int = 1;
    ASSERT p->>'exceptionAt' IS NOT NULL;
    ASSERT p->>'operatorNote' = 'Returned via hub';

    -- Parcel 2: resolve exception as cancelled while preserving exception audit fields
    p := logistics.create_parcel_request(cust_sub, area_a, 'P2', area_a, 'D2', 'Sara', 'Parcel 2', gen_random_uuid());
    pid2 := (p->>'id')::bigint;
    rev2 := (p->>'revision')::bigint;
    p := logistics.operator_update_parcel(pid2, rev2, 'quoted', 1400, 'YER', 'quoted');
    rev2 := (p->>'revision')::bigint;
    p := logistics.approve_customer_parcel_quote(cust_sub, pid2, rev2);
    rev2 := (p->>'revision')::bigint;
    p := logistics.captain_transition_parcel(cap_sub, pid2, rev2, 'accept');
    rev2 := (p->>'revision')::bigint;
    p := logistics.captain_transition_parcel(cap_sub, pid2, rev2, 'pickup');
    rev2 := (p->>'revision')::bigint;
    p := logistics.captain_report_parcel_exception(cap_sub, pid2, rev2, 'recipient_refused', 'Refused');
    rev2 := (p->>'revision')::bigint;

    p := logistics.operator_resolve_parcel_exception(pid2, rev2, 'cancelled', 'Cancelled by operator');
    ASSERT p->>'status' = 'cancelled';
    ASSERT (p->>'revision')::bigint = rev2 + 1;
    ASSERT p->>'exceptionReason' = 'recipient_refused';
    ASSERT (p->>'exceptionCount')::int = 1;
    ASSERT p->>'operatorNote' = 'Cancelled by operator';

    -- Both parcels are in terminal Customer history
    hist := logistics.customer_parcel_history(cust_sub, NULL, NULL);
    ASSERT jsonb_array_length(hist->'active') = 0;
    ASSERT jsonb_array_length(hist->'items') = 2;
END;
$$;
ROLLBACK;
