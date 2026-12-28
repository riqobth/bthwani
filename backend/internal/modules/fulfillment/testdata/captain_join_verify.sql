-- SQL verification for public Captain joining interest requests and Operator review.
-- Run inside a disposable migrated PostgreSQL database.
BEGIN;

DO $$
DECLARE
    v_op_subject uuid := '11111111-1111-4111-8111-111111111101';
    v_cust_subject uuid := '11111111-1111-4111-8111-111111111102';
    v_req_id uuid := '22222222-2222-4222-8222-222222222201';
    v_req_id_2 uuid := '22222222-2222-4222-8222-222222222202';
    v_op_person bigint := 909771;
    v_cust_person bigint := 909772;
    v_people_before bigint;
    v_captains_before bigint;
    v_res jsonb;
    v_id bigint;
    v_id_2 bigint;
BEGIN
    -- Create isolated synthetic operator and non-operator actors.
    INSERT INTO identity.people (id) VALUES (v_op_person), (v_cust_person)
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO identity.identity_links (provider_subject, person_id)
    VALUES (v_op_subject, v_op_person), (v_cust_subject, v_cust_person)
    ON CONFLICT (provider_subject) DO NOTHING;
    INSERT INTO operators.operators (id, person_id, state)
    VALUES (v_op_person, v_op_person, 'active')
    ON CONFLICT (id) DO NOTHING;

    SELECT count(*) INTO v_people_before FROM identity.people;
    SELECT count(*) INTO v_captains_before FROM fulfillment.captains;

    -- Invalid public submissions: missing acknowledgement and invalid vehicle.
    IF fulfillment.submit_captain_join_request(v_req_id, 'خالد المنصور', '777111222', 'صنعاء', 'motorcycle', 'خبرة', false) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 when purpose acknowledgement is false';
    END IF;
    IF fulfillment.submit_captain_join_request(v_req_id, 'خالد المنصور', '777111222', 'صنعاء', 'spaceship', 'خبرة', true) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for invalid vehicle type';
    END IF;

    -- Valid public submission.
    v_res := fulfillment.submit_captain_join_request(v_req_id, '  خالد المنصور  ', ' 777111222 ', ' صنعاء ', 'motorcycle', ' خبرة سنتان ', true);
    IF (v_res->>'status') <> 'new' OR (v_res->>'nextStep') <> 'awaiting_operations_review' THEN
        RAISE EXCEPTION 'unexpected submit receipt: %', v_res;
    END IF;
    v_id := (v_res->>'id')::bigint;

    -- Must not create any person or captain account.
    IF (SELECT count(*) FROM identity.people) <> v_people_before THEN
        RAISE EXCEPTION 'public join request must not create identity.people';
    END IF;
    IF (SELECT count(*) FROM fulfillment.captains) <> v_captains_before THEN
        RAISE EXCEPTION 'public join request must not create fulfillment.captains';
    END IF;

    -- Idempotent replay returns same id.
    v_res := fulfillment.submit_captain_join_request(v_req_id, 'خالد المنصور', '777111222', 'صنعاء', 'motorcycle', 'خبرة سنتان', true);
    IF (v_res->>'id')::bigint <> v_id THEN
        RAISE EXCEPTION 'expected idempotent replay to return %, got %', v_id, v_res;
    END IF;

    -- Conflicting replay returns 409.
    IF fulfillment.submit_captain_join_request(v_req_id, 'شخص آخر', '777111222', 'صنعاء', 'motorcycle', 'خبرة سنتان', true) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on conflicting requestId replay';
    END IF;

    -- Non-operator blocked from listing, contact attempts and decisions.
    IF fulfillment.list_captain_join_requests(v_cust_subject, NULL, 50) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator list';
    END IF;
    IF fulfillment.record_captain_join_contact_attempt(v_cust_subject, v_id, 1, 'phone', 'answered', 'test') <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator contact attempt';
    END IF;
    IF fulfillment.decide_captain_join_request(v_cust_subject, v_id, 1, 'eligible_for_onboarding', 'ok') <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator decision';
    END IF;

    -- Operator list returns the new request.
    v_res := fulfillment.list_captain_join_requests(v_op_subject, 'new', 50);
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res) e WHERE (e->>'id')::bigint = v_id) THEN
        RAISE EXCEPTION 'expected operator list to contain %', v_id;
    END IF;

    -- Contact attempt transitions new -> contacted and increments revision.
    v_res := fulfillment.record_captain_join_contact_attempt(v_op_subject, v_id, 1, 'phone', 'answered', 'تم شرح الخطوات');
    IF (v_res->>'status') <> 'contacted' OR (v_res->>'revision')::integer <> 2 OR jsonb_array_length(v_res->'contactAttempts') <> 1 THEN
        RAISE EXCEPTION 'unexpected contact attempt response: %', v_res;
    END IF;

    -- Stale revision returns 409.
    IF fulfillment.record_captain_join_contact_attempt(v_op_subject, v_id, 1, 'sms', 'no_answer', NULL) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 for stale revision on contact attempt';
    END IF;

    -- Decision eligible_for_onboarding succeeds without creating a captain account.
    v_res := fulfillment.decide_captain_join_request(v_op_subject, v_id, 2, 'eligible_for_onboarding', 'جاهز للتحقق من الهوية');
    IF (v_res->>'status') <> 'eligible_for_onboarding' OR (v_res->>'revision')::integer <> 3 THEN
        RAISE EXCEPTION 'unexpected decision response: %', v_res;
    END IF;
    IF (SELECT count(*) FROM fulfillment.captains) <> v_captains_before THEN
        RAISE EXCEPTION 'eligibility decision must not grant captain role';
    END IF;

    -- Stale revision on decision returns 409.
    IF fulfillment.decide_captain_join_request(v_op_subject, v_id, 2, 'archived', 'stale') <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 for stale revision on decision';
    END IF;

    -- Rejection requires non-empty note.
    v_res := fulfillment.submit_captain_join_request(v_req_id_2, 'سالم ناصر', '777333444', 'عدن', 'car', NULL, true);
    v_id_2 := (v_res->>'id')::bigint;
    IF fulfillment.decide_captain_join_request(v_op_subject, v_id_2, 1, 'rejected', '   ') <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 when rejection note is blank';
    END IF;
    v_res := fulfillment.decide_captain_join_request(v_op_subject, v_id_2, 1, 'rejected', 'لا توجد تغطية في المنطقة حاليًا');
    IF (v_res->>'status') <> 'rejected' THEN
        RAISE EXCEPTION 'expected rejected status, got %', v_res;
    END IF;

    RAISE NOTICE 'PASS captain_join_verify';
END;
$$;

ROLLBACK;
