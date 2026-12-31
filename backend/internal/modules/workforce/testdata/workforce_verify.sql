BEGIN;

-- Create two isolated synthetic people and verify store actor isolation.
INSERT INTO identity.people(id) VALUES (900000000201), (900000000202);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('44444444-4444-4444-8444-444444444401', 900000000201),
    ('55555555-5555-4555-8555-555555555502', 900000000202);

CREATE TEMP TABLE _wf_check(people_before bigint, store_a bigint, owner_sub uuid);
INSERT INTO _wf_check
SELECT
    (SELECT count(*) FROM identity.people),
    (SELECT s.id FROM merchants.stores s JOIN identity.identity_links l ON l.person_id = identity.current_staff_owner(s.id) ORDER BY s.id LIMIT 1),
    (SELECT l.provider_subject FROM merchants.stores s JOIN identity.identity_links l ON l.person_id = identity.current_staff_owner(s.id) ORDER BY s.id LIMIT 1);
GRANT SELECT ON _wf_check TO scope_runtime;

SET ROLE scope_runtime;

DO $$
DECLARE
    op_sub uuid := '33333333-3333-4333-8333-333333333399';
    outsider_sub uuid := '55555555-5555-4555-8555-555555555502';
    store_a bigint;
    store_owner_sub uuid;
    comp_emp jsonb;
    comp_id bigint;
    comp_rev bigint;
    store_emp jsonb;
    store_emp_id bigint;
    store_emp_rev bigint;
    shift_res jsonb;
    shift_id bigint;
    shift_rev bigint;
    ended_res jsonb;
    body jsonb;
BEGIN
    SELECT c.store_a, c.owner_sub INTO store_a, store_owner_sub FROM _wf_check c;

    -- 1. Create a company employee (does NOT create identity.people or grants)
    body := jsonb_build_object(
        'fullName', 'أحمد سالم',
        'jobTitle', 'محاسب رئيسي',
        'department', 'المالية',
        'phone', '+967771112233',
        'employmentStatus', 'active',
        'startDate', '2026-01-10',
        'notes', 'سجل عمل تجريبي',
        'documents', jsonb_build_array(
            jsonb_build_object('title', 'بطاقة الهوية', 'kind', 'id_card', 'refCode', 'ID-1001', 'expiresAt', '2029-01-10')
        )
    );
    comp_emp := workforce.company_save_employee(op_sub, 'cccccccc-cccc-4ccc-8ccc-cccccccc0001', NULL, NULL, body);
    comp_id := (comp_emp->>'id')::bigint;
    comp_rev := (comp_emp->>'revision')::bigint;
    IF comp_emp->>'scope' <> 'company' OR comp_emp->>'storeId' IS NOT NULL THEN
        RAISE EXCEPTION 'expected company scope with null storeId, got %', comp_emp;
    END IF;

    -- 2. Idempotent replay returns exact same response
    IF workforce.company_save_employee(op_sub, 'cccccccc-cccc-4ccc-8ccc-cccccccc0001', NULL, NULL, body) <> comp_emp THEN
        RAISE EXCEPTION 'company_save_employee replay mismatch';
    END IF;

    -- 3. Replay with mismatched payload returns 409
    IF workforce.company_save_employee(op_sub, 'cccccccc-cccc-4ccc-8ccc-cccccccc0001', NULL, NULL, jsonb_set(body, '{jobTitle}', '"معدل"')) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on mismatched replay payload';
    END IF;

    -- 4. Update company employee & verify revision conflict
    comp_emp := workforce.company_save_employee(
        op_sub,
        'cccccccc-cccc-4ccc-8ccc-cccccccc0002',
        comp_id,
        comp_rev,
        jsonb_set(body, '{jobTitle}', '"مدير مالي"')
    );
    IF (comp_emp->>'revision')::bigint <> comp_rev + 1 THEN
        RAISE EXCEPTION 'expected revision increment';
    END IF;
    IF workforce.company_save_employee(
        op_sub,
        'cccccccc-cccc-4ccc-8ccc-cccccccc0003',
        comp_id,
        comp_rev,
        body
    ) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on stale revision';
    END IF;
    comp_rev := (comp_emp->>'revision')::bigint;

    -- 5. Add shift for company employee
    shift_res := workforce.company_save_shift(
        op_sub,
        'cccccccc-cccc-4ccc-8ccc-cccccccc0004',
        comp_id,
        NULL,
        NULL,
        jsonb_build_object('dayOfWeek', 0, 'startTime', '09:00', 'endTime', '17:00', 'label', 'صباحي', 'active', true)
    );
    shift_id := (shift_res->>'id')::bigint;
    shift_rev := (shift_res->>'revision')::bigint;
    IF shift_id IS NULL OR shift_res->>'scope' <> 'company' THEN
        RAISE EXCEPTION 'unexpected shift result %', shift_res;
    END IF;

    -- 6. End employment preserves history and deactivates shifts
    ended_res := workforce.company_end_employee(
        op_sub,
        'cccccccc-cccc-4ccc-8ccc-cccccccc0005',
        comp_id,
        comp_rev,
        '2026-12-30',
        'نهاية العقد'
    );
    IF ended_res->>'employmentStatus' <> 'ended' OR ended_res->>'endDate' <> '2026-12-30' THEN
        RAISE EXCEPTION 'expected ended status and endDate, got %', ended_res;
    END IF;
    IF (ended_res->>'shiftCount')::integer <> 0 OR jsonb_array_length(ended_res->'shifts') <> 1 THEN
        RAISE EXCEPTION 'expected shift history preserved but deactivated, got %', ended_res;
    END IF;

    -- Ended employee cannot be edited
    IF workforce.company_save_employee(
        op_sub,
        'cccccccc-cccc-4ccc-8ccc-cccccccc0006',
        comp_id,
        (ended_res->>'revision')::bigint,
        body
    ) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 editing ended employee';
    END IF;

    -- 7. Store isolation checks (using pre-captured store_a and owner_sub)
    IF store_a IS NOT NULL AND store_owner_sub IS NOT NULL THEN
        -- Outsider cannot list or create store employees
        IF workforce.store_employee_page(outsider_sub, store_a, NULL, NULL, 0) IS NOT NULL THEN
            RAISE EXCEPTION 'outsider must not list store employees';
        END IF;

        -- Store owner cannot view company employee via store endpoint
        IF workforce.store_employee_detail(store_owner_sub, store_a, comp_id) <> '404'::jsonb THEN
            RAISE EXCEPTION 'store owner must not access company employee';
        END IF;

        -- Store owner creates store employee
        store_emp := workforce.store_save_employee(
            store_owner_sub,
            store_a,
            'dddddddd-dddd-4ddd-8ddd-dddddddd0001',
            NULL,
            NULL,
            jsonb_build_object(
                'fullName', 'خالد محمد',
                'jobTitle', 'بائع',
                'department', 'المبيعات',
                'phone', '+967772223344',
                'employmentStatus', 'active',
                'startDate', '2026-06-01',
                'notes', '',
                'documents', '[]'::jsonb
            )
        );
        store_emp_id := (store_emp->>'id')::bigint;
        store_emp_rev := (store_emp->>'revision')::bigint;
        IF store_emp->>'scope' <> 'store' OR (store_emp->>'storeId')::bigint <> store_a THEN
            RAISE EXCEPTION 'expected store scope for store %, got %', store_a, store_emp;
        END IF;

        -- Company endpoint cannot access store employee
        IF workforce.company_employee_detail(store_emp_id) <> '404'::jsonb THEN
            RAISE EXCEPTION 'company endpoint must not access store employee';
        END IF;

        -- Outsider cannot access store employee detail
        IF workforce.store_employee_detail(outsider_sub, store_a, store_emp_id) IS NOT NULL THEN
            RAISE EXCEPTION 'outsider must not access store employee';
        END IF;
    END IF;
END;
$$;

RESET ROLE;
DO $$
DECLARE
    before_count bigint;
    after_count bigint;
BEGIN
    SELECT people_before INTO before_count FROM _wf_check;
    SELECT count(*) INTO after_count FROM identity.people;
    IF after_count <> before_count THEN
        RAISE EXCEPTION 'creating employee must not create identity.people rows (before=%, after=%)', before_count, after_count;
    END IF;
END;
$$;

ROLLBACK;
