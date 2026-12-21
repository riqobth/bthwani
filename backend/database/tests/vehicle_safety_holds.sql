\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

-- Synthetic actors, store, orders and funding only. Nothing is committed.
INSERT INTO identity.people(id) VALUES (90501), (90502), (90503), (90504);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('90501000-0000-4000-8000-000000000001', 90501), -- active operator
    ('90502000-0000-4000-8000-000000000001', 90502), -- store owner
    ('90503000-0000-4000-8000-000000000001', 90503), -- customer
    ('90504000-0000-4000-8000-000000000001', 90504); -- captain

INSERT INTO operators.operators(id, person_id, state) VALUES (90501, 90501, 'active');
INSERT INTO merchants.merchants(id, person_id, state) VALUES (90502, 90502, 'active');
-- Isolate from any captains created by prior migration fixtures (rolled back at end).
UPDATE fulfillment.captains SET available_until = NULL WHERE person_id <> 90504;
INSERT INTO fulfillment.captains(person_id, active, available_until)
    VALUES (90504, true, clock_timestamp() + interval '1 hour');

DO $$
DECLARE
    op uuid := '90501000-0000-4000-8000-000000000001';
    owner_u uuid := '90502000-0000-4000-8000-000000000001';
    cust uuid := '90503000-0000-4000-8000-000000000001';
    cap uuid := '90504000-0000-4000-8000-000000000001';
    req_place uuid := '90500000-0000-4000-8000-000000000010';
    req_rel uuid := '90500000-0000-4000-8000-000000000020';
    city bigint;
    area bigint;
    store bigint;
    item bigint;
    ord_new bigint;
    ord_pre_auth bigint;
    ord_custody bigint;
    rev_new bigint;
    rev_pre_auth bigint;
    rev_custody bigint;
    cust_acc bigint;
    clearing bigint;
    entry bigint;
    v jsonb;
    h jsonb;
    h2 jsonb;
    cap_holds jsonb;
    op_holds jsonb;
    rev bigint;
BEGIN
    city := geography.create_city(op, 'YE', 'مدينة اختبار السلامة');
    area := geography.create_service_area(op, city, 'منطقة اختبار السلامة');
    store := merchants.create_draft(owner_u, '90502000-0000-4000-8000-000000000002', 'متجر اختبار السلامة');
    ASSERT merchants.save_draft(owner_u, store, 1, 'متجر اختبار السلامة', 'عدن', 'شارع', 'بقالة', 'submitted') = 2;
    ASSERT merchants.review_submission(op, store, 2, 'publish', '') = 3;
    ASSERT merchants.set_store_availability(owner_u, store, 1, true, '', true, true, next_service_area_ids => ARRAY[area]) = 2;
    item := catalog.create_item(owner_u, store, '90502000-0000-4000-8000-000000000003', 'صنف اختبار', 'علبة', 500, 'YER', 20, true);

    -- Fund customer wallet with synthetic top-up balanced against clearing
    cust_acc := finance.ensure_account('customer', 90503, 'available', 'YER');
    clearing := finance.ensure_account('platform', 0, 'clearing', 'YER');
    entry := finance.next_entry('fixture_safety_hold_topup', 'topup', 90503, 'YER', 5000);
    INSERT INTO finance.postings(entry_id, account_id, amount_minor) VALUES (entry, clearing, -5000), (entry, cust_acc, 5000);
    UPDATE finance.accounts SET balance_minor = balance_minor - 5000 WHERE id = clearing;
    UPDATE finance.accounts SET balance_minor = balance_minor + 5000 WHERE id = cust_acc;

    ord_new := commerce.create_order_with_tender(cust, store, '90503000-0000-4000-8000-000000000011',
        ARRAY[item], ARRAY[1], 'delivery', area, 'شارع 1', 'مستلم', 'bthwani', NULL, NULL, NULL, 'wallet');
    ord_pre_auth := commerce.create_order_with_tender(cust, store, '90503000-0000-4000-8000-000000000012',
        ARRAY[item], ARRAY[1], 'delivery', area, 'شارع 2', 'مستلم', 'bthwani', NULL, NULL, NULL, 'wallet');
    ord_custody := commerce.create_order_with_tender(cust, store, '90503000-0000-4000-8000-000000000013',
        ARRAY[item], ARRAY[1], 'delivery', area, 'شارع 3', 'مستلم', 'bthwani', NULL, NULL, NULL, 'wallet');
    ASSERT ord_new > 0 AND ord_pre_auth > 0 AND ord_custody > 0;

    ASSERT finance.hold_order_payment(cust, ord_new, gen_random_uuid()) > 0;
    ASSERT finance.hold_order_payment(cust, ord_pre_auth, gen_random_uuid()) > 0;
    ASSERT finance.hold_order_payment(cust, ord_custody, gen_random_uuid()) > 0;
    UPDATE commerce.orders SET status = 'ready' WHERE id IN (ord_new, ord_pre_auth, ord_custody);
    SELECT revision INTO rev_new FROM commerce.orders WHERE id = ord_new;
    SELECT revision INTO rev_pre_auth FROM commerce.orders WHERE id = ord_pre_auth;
    SELECT revision INTO rev_custody FROM commerce.orders WHERE id = ord_custody;

    -- Remove unused variable note; run safety-hold/vehicle/reminder checks as scope_runtime
    -- and transition checks as owner role (matching platform_captain_cash_coverage.sql).
    EXECUTE 'SET LOCAL ROLE scope_runtime';

    -- Direct table access must be denied to scope_runtime
    BEGIN
        PERFORM 1 FROM fulfillment.vehicle_safety_holds LIMIT 1;
        ASSERT false, 'direct table select must be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Captain registers vehicle (rev 1) and Operator verifies it (rev 2)
    v := fulfillment.upsert_captain_vehicle(cap, 'motorcycle', 'SH-101', 'Honda', 'Blue', 0);
    ASSERT (v->>'revision')::bigint = 1;
    v := fulfillment.operator_review_vehicle(90504, 1, 'verified', 'Approved');
    ASSERT (v->>'revision')::bigint = 2 AND v->>'verificationState' = 'verified';

    -- Personal maintenance reminder does NOT block delivery request or claim
    PERFORM fulfillment.captain_maintenance_reminder(cap, true, 0, DATE '2020-01-01');
    RESET ROLE;
    rev_custody := fulfillment.transition(cust, ord_custody, rev_custody, 'request', NULL);
    ASSERT rev_custody > 0, 'personal reminder must not block request';
    rev_custody := fulfillment.transition(cap, ord_custody, rev_custody, 'claim', NULL);
    ASSERT rev_custody > 0, 'personal reminder must not block claim';
    rev_custody := fulfillment.transition(owner_u, ord_custody, rev_custody, 'authorize', store);
    ASSERT rev_custody > 0, 'authorize should succeed before hold';

    -- ord_pre_auth is offered and claimed BEFORE hold is placed
    rev_pre_auth := fulfillment.transition(cust, ord_pre_auth, rev_pre_auth, 'request', NULL);
    ASSERT rev_pre_auth > 0;
    rev_pre_auth := fulfillment.transition(cap, ord_pre_auth, rev_pre_auth, 'claim', NULL);
    ASSERT rev_pre_auth > 0;

    EXECUTE 'SET LOCAL ROLE scope_runtime';
    -- Non-operator cannot place a safety hold or read operator list
    ASSERT fulfillment.place_vehicle_safety_hold(cap, req_place, 90504, 2, 'Brake fault', 'Certified brake repair') IS NULL;
    ASSERT fulfillment.operator_vehicle_safety_holds(cap, 90504) IS NULL;

    -- Validation errors
    BEGIN
        PERFORM fulfillment.place_vehicle_safety_hold(op, req_place, 90504, 2, '', 'Repair');
        ASSERT false, 'empty reason must fail';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM fulfillment.place_vehicle_safety_hold(op, req_place, 90504, 2, 'Brake fault', '   ');
        ASSERT false, 'empty return conditions must fail';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    -- Stale vehicle revision rejected
    BEGIN
        PERFORM fulfillment.place_vehicle_safety_hold(op, req_place, 90504, 1, 'Brake fault', 'Certified brake repair');
        ASSERT false, 'stale vehicle revision must conflict';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;

    -- Place safety hold at revision 2
    h := fulfillment.place_vehicle_safety_hold(op, req_place, 90504, 2, 'Brake fault', 'Certified brake repair');
    ASSERT (h->>'active')::boolean = true;
    ASSERT (h->>'placedVehicleRevision')::bigint = 2;
    ASSERT h->>'reason' = 'Brake fault' AND h->>'returnConditions' = 'Certified brake repair';

    -- Idempotent replay returns same hold
    h2 := fulfillment.place_vehicle_safety_hold(op, req_place, 90504, 2, 'Brake fault', 'Certified brake repair');
    ASSERT (h2->>'id')::bigint = (h->>'id')::bigint;

    -- Conflicting replay with same request_key fails
    BEGIN
        PERFORM fulfillment.place_vehicle_safety_hold(op, req_place, 90504, 2, 'Different reason', 'Certified brake repair');
        ASSERT false, 'conflicting idempotent replay must fail';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;

    -- Second active hold on same captain vehicle rejected
    BEGIN
        PERFORM fulfillment.place_vehicle_safety_hold(op, '90500000-0000-4000-8000-000000000011', 90504, 2, 'Tire wear', 'Replace tires');
        ASSERT false, 'duplicate active hold must fail';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;

    -- Captain account stays active and vehicle verificationState is untouched
    v := fulfillment.get_captain_vehicle(cap);
    ASSERT v->>'verificationState' = 'verified';

    -- Captain & Operator can read the active hold
    cap_holds := fulfillment.captain_vehicle_safety_holds(cap);
    ASSERT jsonb_array_length(cap_holds) = 1 AND (cap_holds->0->>'active')::boolean = true;
    op_holds := fulfillment.operator_vehicle_safety_holds(op, 90504);
    ASSERT jsonb_array_length(op_holds) = 1;

    RESET ROLE;
    -- Captain account remains active independently of vehicle safety hold
    ASSERT (SELECT active FROM fulfillment.captains WHERE person_id = 90504) = true;

    -- New request blocked when only available captain has an active safety hold
    ASSERT fulfillment.transition(cust, ord_new, rev_new, 'request', NULL) = -1,
        'request must not offer when only captain is safety-held';

    -- Authorize on already-claimed order (before pickup custody) is blocked
    ASSERT fulfillment.transition(owner_u, ord_pre_auth, rev_pre_auth, 'authorize', store) = -1,
        'authorize must block safety-held vehicle before custody';

    -- Active custody (already authorized) can still proceed through pickup and receive safely
    rev_custody := fulfillment.transition(cap, ord_custody, rev_custody, 'pickup', NULL);
    ASSERT rev_custody > 0, 'pickup on existing authorized custody must stay unblocked';
    rev_custody := fulfillment.transition(cust, ord_custody, rev_custody, 'receive', NULL);
    ASSERT rev_custody > 0, 'receive on existing custody must stay unblocked';

    EXECUTE 'SET LOCAL ROLE scope_runtime';
    -- Editing vehicle details (rev 2 -> rev 3) does NOT clear the active safety hold
    v := fulfillment.upsert_captain_vehicle(cap, 'motorcycle', 'SH-101-B', 'Honda', 'Red', 2);
    ASSERT (v->>'revision')::bigint = 3;
    RESET ROLE;
    ASSERT fulfillment.transition(cust, ord_new, rev_new, 'request', NULL) = -1,
        'changing vehicle revision must not bypass active hold';

    EXECUTE 'SET LOCAL ROLE scope_runtime';
    -- Release with stale revision fails
    BEGIN
        PERFORM fulfillment.release_vehicle_safety_hold(op, req_rel, (h->>'id')::bigint, 2, 'Inspection passed');
        ASSERT false, 'release with stale revision must conflict';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;

    -- Non-operator cannot release
    ASSERT fulfillment.release_vehicle_safety_hold(cap, req_rel, (h->>'id')::bigint, 3, 'Self release') IS NULL;

    -- Release at current revision 3 succeeds and retains history
    h2 := fulfillment.release_vehicle_safety_hold(op, req_rel, (h->>'id')::bigint, 3, 'Brakes replaced and verified');
    ASSERT (h2->>'active')::boolean = false;
    ASSERT (h2->>'releasedVehicleRevision')::bigint = 3;
    ASSERT h2->>'releaseNote' = 'Brakes replaced and verified';

    -- Idempotent release replay returns same released hold
    h2 := fulfillment.release_vehicle_safety_hold(op, req_rel, (h->>'id')::bigint, 3, 'Brakes replaced and verified');
    ASSERT (h2->>'active')::boolean = false AND (h2->>'id')::bigint = (h->>'id')::bigint;

    RESET ROLE;
    -- After release, request/claim/authorize succeed again
    rev_new := fulfillment.transition(cust, ord_new, rev_new, 'request', NULL);
    ASSERT rev_new > 0, 'request must succeed after hold release';
    rev_new := fulfillment.transition(cap, ord_new, rev_new, 'claim', NULL);
    ASSERT rev_new > 0, 'claim must succeed after hold release';
    rev_new := fulfillment.transition(owner_u, ord_new, rev_new, 'authorize', store);
    ASSERT rev_new > 0, 'authorize must succeed after hold release';
END;
$$;

ROLLBACK;
