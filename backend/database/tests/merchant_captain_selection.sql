\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

INSERT INTO identity.people(id) VALUES (93501), (93502), (93503), (93504), (93505), (93506);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('93501000-0000-4000-8000-000000000001', 93501), -- operator
    ('93502000-0000-4000-8000-000000000001', 93502), -- store owner
    ('93503000-0000-4000-8000-000000000001', 93503), -- customer
    ('93504000-0000-4000-8000-000000000001', 93504), -- captain A (eligible)
    ('93505000-0000-4000-8000-000000000001', 93505), -- captain B (eligible)
    ('93506000-0000-4000-8000-000000000001', 93506); -- captain C (safety-held)

INSERT INTO operators.operators(id, person_id, state) VALUES (93501, 93501, 'active');
INSERT INTO merchants.merchants(id, person_id, state) VALUES (93502, 93502, 'active');
-- Isolate from any captains created by prior migration fixtures (rolled back at end).
UPDATE fulfillment.captains SET available_until = NULL WHERE person_id NOT IN (93504, 93505, 93506);
INSERT INTO fulfillment.captains(person_id, active, available_until) VALUES
    (93504, true, clock_timestamp() + interval '1 hour'),
    (93505, true, clock_timestamp() + interval '1 hour'),
    (93506, true, clock_timestamp() + interval '1 hour');

DO $$
DECLARE
    op uuid := '93501000-0000-4000-8000-000000000001';
    owner_u uuid := '93502000-0000-4000-8000-000000000001';
    cust uuid := '93503000-0000-4000-8000-000000000001';
    cap_a uuid := '93504000-0000-4000-8000-000000000001';
    cap_b uuid := '93505000-0000-4000-8000-000000000001';
    cap_c uuid := '93506000-0000-4000-8000-000000000001';
    city bigint;
    area bigint;
    store bigint;
    item bigint;
    ord bigint;
    rev bigint;
    acc bigint;
    clr bigint;
    e bigint;
    cands jsonb;
BEGIN
    city := geography.create_city(op, 'YE', 'Selection City');
    area := geography.create_service_area(op, city, 'Selection Area');
    store := merchants.create_draft(owner_u, '93502000-0000-4000-8000-000000000002', 'Selection Store');
    ASSERT merchants.save_draft(owner_u, store, 1, 'Selection Store', 'Aden', 'St', 'Cat', 'submitted') = 2;
    ASSERT merchants.review_submission(op, store, 2, 'publish', '') = 3;
    ASSERT merchants.set_store_availability(owner_u, store, 1, true, '', true, true, next_service_area_ids => ARRAY[area]) = 2;
    item := catalog.create_item(owner_u, store, '93502000-0000-4000-8000-000000000003', 'Item', 'Box', 500, 'YER', 10, true);
    acc := finance.ensure_account('customer', 93503, 'available', 'YER');
    clr := finance.ensure_account('platform', 0, 'clearing', 'YER');
    e := finance.next_entry('sel_topup', 'topup', 93503, 'YER', 2000);
    INSERT INTO finance.postings(entry_id, account_id, amount_minor) VALUES (e, clr, -2000), (e, acc, 2000);
    UPDATE finance.accounts SET balance_minor = balance_minor - 2000 WHERE id = clr;
    UPDATE finance.accounts SET balance_minor = balance_minor + 2000 WHERE id = acc;

    ord := commerce.create_order_with_tender(cust, store, '93503000-0000-4000-8000-000000000011',
        ARRAY[item], ARRAY[1], 'delivery', area, 'St', 'Rec', 'bthwani', NULL, NULL, NULL, 'wallet');
    ASSERT finance.hold_order_payment(cust, ord, gen_random_uuid()) > 0;
    UPDATE commerce.orders SET status = 'ready' WHERE id = ord;
    SELECT revision INTO rev FROM commerce.orders WHERE id = ord;

    -- Register vehicle for cap_c and place safety hold
    EXECUTE 'SET LOCAL ROLE scope_runtime';
    PERFORM fulfillment.upsert_captain_vehicle(cap_c, 'motorcycle', 'PRIV-999', 'Honda', 'Red', 0);
    PERFORM fulfillment.place_vehicle_safety_hold(op, '93500000-0000-4000-8000-000000000050', 93506, 1, 'Brake issue', 'Repair');

    -- Unauthorized actor cannot list candidates
    ASSERT fulfillment.list_store_bthwani_candidates(cust, store) IS NULL;
    ASSERT fulfillment.list_store_bthwani_candidates(cap_a, store) IS NULL;

    -- Merchant sees only cap_a and cap_b (cap_c excluded due to safety hold), without plate/private fields
    cands := fulfillment.list_store_bthwani_candidates(owner_u, store);
    ASSERT jsonb_array_length(cands) = 2, 'only eligible captains listed';
    ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(cands) x WHERE (x->>'captainPersonId')::bigint = 93506);
    ASSERT NOT (cands->0 ? 'plateNumber');

    RESET ROLE;
    IF EXISTS (SELECT 1 FROM public.goose_db_version WHERE version_id=183 AND is_applied) THEN
        EXECUTE 'SET LOCAL ROLE scope_runtime';
        ASSERT fulfillment.reoffer_automatic(owner_u, store, ord, rev) = -1,
            'Automatic reoffer requires an existing delivery';
        RESET ROLE;
    END IF;
    EXECUTE 'SET LOCAL ROLE scope_runtime';

    -- Safety-held captain cannot be targeted
    ASSERT fulfillment.offer_to_bthwani_captain(owner_u, store, ord, rev, 93506) = -1;
    -- Unauthorized actor cannot target
    ASSERT fulfillment.offer_to_bthwani_captain(cust, store, ord, rev, 93504) = 0;

    -- Merchant sends targeted offer to cap_a
    ASSERT fulfillment.offer_to_bthwani_captain(owner_u, store, ord, rev, 93504) = rev + 1;
    -- Idempotent replay returns same revision
    ASSERT fulfillment.offer_to_bthwani_captain(owner_u, store, ord, rev, 93504) = rev + 1;
    rev := rev + 1;

    -- No Store affiliation membership was created
    RESET ROLE;
    IF EXISTS (SELECT 1 FROM public.goose_db_version WHERE version_id=182 AND is_applied) THEN
        ASSERT fulfillment.offer_to_bthwani_captain(owner_u, store, ord, rev - 1, 93505) = -1,
            'A changed Captain is a conflicting retry';
    END IF;

    ASSERT NOT EXISTS (SELECT 1 FROM fulfillment.memberships WHERE person_id = 93504 AND store_id = store);

    -- Captain board visibility: targeted offer visible ONLY to cap_a with targeted=true, hidden from cap_b and safety-held cap_c
    ASSERT EXISTS (SELECT 1 FROM fulfillment.captain_board WHERE provider_subject = cap_a AND order_id = ord AND targeted = true),
        'targeted captain must see targeted offer with targeted=true';
    ASSERT NOT EXISTS (SELECT 1 FROM fulfillment.captain_board WHERE provider_subject = cap_b AND order_id = ord),
        'other captain must NOT see targeted offer';
    ASSERT NOT EXISTS (SELECT 1 FROM fulfillment.captain_board WHERE provider_subject = cap_c AND order_id = ord),
        'safety-held captain must NOT see targeted offer';

    -- cap_b CANNOT claim or decline cap_a's targeted offer
    ASSERT fulfillment.transition(cap_b, ord, rev, 'claim', NULL) = 0;
    ASSERT fulfillment.transition(cap_b, ord, rev, 'decline', NULL) = 0;

    -- cap_a declines the targeted offer (consent preserved)
    rev := fulfillment.transition(cap_a, ord, rev, 'decline', NULL);
    ASSERT rev > 0;
    IF EXISTS (SELECT 1 FROM public.goose_db_version WHERE version_id=181 AND is_applied) THEN
        ASSERT EXISTS (SELECT 1 FROM commerce.store_orders WHERE provider_subject=owner_u AND id=ord AND delivery_status='withdrawn'),
            'Store must see the withdrawn delivery for recovery';
        ASSERT NOT EXISTS (SELECT 1 FROM commerce.customer_orders WHERE id=ord AND delivery_status='withdrawn'),
            'Store recovery state must not change the Customer projection';
        ASSERT NOT EXISTS (SELECT 1 FROM commerce.store_orders WHERE provider_subject=cust AND id=ord),
            'Customer must not see Store order projection';
    ELSE
        ASSERT NOT EXISTS (SELECT 1 FROM commerce.store_orders WHERE provider_subject=owner_u AND id=ord AND delivery_status='withdrawn'),
            'Historical Store projection must retain its original visibility';
    END IF;

    -- Merchant returns to automatic distribution via reoffer_automatic
    EXECUTE 'SET LOCAL ROLE scope_runtime';
    rev := fulfillment.reoffer_automatic(owner_u, store, ord, rev);
    ASSERT rev > 0;

    -- Under automatic distribution: cap_a and cap_b see it with targeted=false, safety-held cap_c still does NOT
    RESET ROLE;
    ASSERT EXISTS (SELECT 1 FROM fulfillment.captain_board WHERE provider_subject = cap_a AND order_id = ord AND targeted = false);
    ASSERT EXISTS (SELECT 1 FROM fulfillment.captain_board WHERE provider_subject = cap_b AND order_id = ord AND targeted = false);
    ASSERT NOT EXISTS (SELECT 1 FROM fulfillment.captain_board WHERE provider_subject = cap_c AND order_id = ord),
        'safety-held captain must NOT see automatic offer';

    -- Under automatic distribution (target_captain_id IS NULL), no unassigned captain may decline
    ASSERT fulfillment.transition(cap_b, ord, rev, 'decline', NULL) = 0,
        'unassigned captain must NOT decline automatic offer';

    -- Now cap_b CAN claim under automatic distribution!
    rev := fulfillment.transition(cap_b, ord, rev, 'claim', NULL);
    ASSERT rev > 0;
    ASSERT (SELECT target_captain_id FROM fulfillment.deliveries WHERE order_id = ord) IS NULL;
    ASSERT (SELECT captain_id FROM fulfillment.deliveries WHERE order_id = ord) = 93505;
END;
$$;

ROLLBACK;
