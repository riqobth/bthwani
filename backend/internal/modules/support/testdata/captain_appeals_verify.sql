-- Isolated verification fixture for Decision #296: Captain appeals preserving original decision.
BEGIN;
DO $$
DECLARE
    captain_sub uuid := '00000000-0000-4000-8000-000000009601';
    customer_sub uuid := '00000000-0000-4000-8000-000000009602';
    operator_sub uuid := '00000000-0000-4000-8000-000000009603';
    captain_pid bigint := 960101;
    customer_pid bigint := 960102;
    operator_pid bigint := 960103;
    res jsonb;
    replay jsonb;
    appeal_id bigint;
    failed boolean;
BEGIN
    INSERT INTO identity.people(id) VALUES (captain_pid), (customer_pid), (operator_pid)
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
        (captain_sub, captain_pid),
        (customer_sub, customer_pid),
        (operator_sub, operator_pid)
    ON CONFLICT (provider_subject) DO NOTHING;

    INSERT INTO operators.operators(id, person_id, state) VALUES (operator_pid, operator_pid, 'active')
    ON CONFLICT (id) DO NOTHING;

    INSERT INTO fulfillment.captains(person_id, active, availability_revision) VALUES (captain_pid, true, 1)
    ON CONFLICT (person_id) DO UPDATE SET active = true;

    -- Non-captain cannot submit an appeal.
    res := support.submit_captain_appeal(
        customer_sub, '10000000-0000-4000-8000-000000009601',
        'rating', 'delivery:9001', 'تقييم 2 من 5', 'التأخير بسبب إغلاق الطريق'
    );
    IF res <> '403'::jsonb THEN
        RAISE EXCEPTION 'Expected 403 for non-captain appeal, got %', res;
    END IF;

    -- Captain submits appeal.
    res := support.submit_captain_appeal(
        captain_sub, '10000000-0000-4000-8000-000000009602',
        'rating', 'delivery:9001', 'تقييم 2 من 5', 'التأخير بسبب إغلاق الطريق'
    );
    IF res->>'state' <> 'submitted' OR res->>'originalDecision' <> 'تقييم 2 من 5' THEN
        RAISE EXCEPTION 'Unexpected submit result: %', res;
    END IF;
    appeal_id := (res->>'id')::bigint;

    -- Idempotent replay returns same appeal.
    replay := support.submit_captain_appeal(
        captain_sub, '10000000-0000-4000-8000-000000009602',
        'rating', 'delivery:9001', 'تقييم 2 من 5', 'التأخير بسبب إغلاق الطريق'
    );
    IF (replay->>'id')::bigint <> appeal_id THEN
        RAISE EXCEPTION 'Expected idempotent replay, got % vs %', replay, res;
    END IF;

    -- Mismatched replay returns 409.
    res := support.submit_captain_appeal(
        captain_sub, '10000000-0000-4000-8000-000000009602',
        'rating', 'delivery:9001', 'تقييم 1 من 5', 'سبب مختلف'
    );
    IF res <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 on mismatched replay, got %', res;
    END IF;

    -- Duplicate active appeal on same target returns 409.
    res := support.submit_captain_appeal(
        captain_sub, '10000000-0000-4000-8000-000000009603',
        'rating', 'delivery:9001', 'تقييم 2 من 5', 'اعتراض ثانٍ'
    );
    IF res <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 on duplicate active appeal, got %', res;
    END IF;

    -- Captain cannot list operator queue.
    IF support.operator_list_captain_appeals(captain_sub, NULL, NULL) <> '403'::jsonb THEN
        RAISE EXCEPTION 'Expected 403 for captain reading operator appeals queue';
    END IF;

    -- Captain sees own appeal.
    res := support.list_captain_appeals(captain_sub, NULL);
    IF jsonb_array_length(res->'items') <> 1 THEN
        RAISE EXCEPTION 'Expected 1 appeal for captain, got %', res;
    END IF;

    -- Operator moves to under_review.
    res := support.operator_review_captain_appeal(operator_sub, appeal_id, 'under_review', NULL);
    IF res->>'state' <> 'under_review' THEN
        RAISE EXCEPTION 'Expected under_review, got %', res;
    END IF;

    -- Cannot resolve without outcome note.
    res := support.operator_review_captain_appeal(operator_sub, appeal_id, 'overturned', NULL);
    IF res <> '400'::jsonb THEN
        RAISE EXCEPTION 'Expected 400 without outcome note, got %', res;
    END IF;

    -- Original decision is immutable.
    failed := false;
    BEGIN
        UPDATE support.captain_appeals SET original_decision = 'tampered' WHERE id = appeal_id;
    EXCEPTION WHEN check_violation THEN
        failed := true;
    END;
    IF NOT failed THEN
        RAISE EXCEPTION 'Expected check_violation when modifying original_decision';
    END IF;

    -- Operator overturns appeal with outcome note; original decision remains preserved.
    res := support.operator_review_captain_appeal(operator_sub, appeal_id, 'overturned', 'تم التحقق من إغلاق الطريق وإلغاء الأثر');
    IF res->>'state' <> 'overturned' OR res->>'originalDecision' <> 'تقييم 2 من 5' THEN
        RAISE EXCEPTION 'Expected overturned with preserved originalDecision, got %', res;
    END IF;

    -- Resolved appeal cannot transition again.
    res := support.operator_review_captain_appeal(operator_sub, appeal_id, 'upheld', 'محاولة تغيير');
    IF res <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 on resolved appeal re-review, got %', res;
    END IF;
END;
$$;
ROLLBACK;
