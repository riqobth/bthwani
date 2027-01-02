-- Verify Decision #272: Peak-hour Operator multi-order assignment to one Captain.
-- All changes are rolled back at the end.
BEGIN;

-- Use isolated high IDs to avoid colliding with existing fixtures.
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (911001), (911002), (911003), (911004), (911005);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('00000000-0000-4000-8000-000000911001', 911001), -- operator
    ('00000000-0000-4000-8000-000000911002', 911002), -- merchant owner
    ('00000000-0000-4000-8000-000000911003', 911003), -- customer
    ('00000000-0000-4000-8000-000000911004', 911004), -- eligible captain
    ('00000000-0000-4000-8000-000000911005', 911005); -- captain with held vehicle

INSERT INTO operators.operators(id, person_id, state) OVERRIDING SYSTEM VALUE VALUES (911001, 911001, 'active');
INSERT INTO merchants.merchants(id, person_id, state) OVERRIDING SYSTEM VALUE VALUES (911002, 911002, 'active');
INSERT INTO merchants.stores(id, name) OVERRIDING SYSTEM VALUE VALUES (911002, 'Peak Dispatch Store');
INSERT INTO merchants.store_owners(store_id, merchant_id) VALUES (911002, 911002);
INSERT INTO identity.store_access_grants(person_id, store_id) VALUES (911002, 911002);

INSERT INTO fulfillment.captains(person_id, active, available_until, availability_revision) VALUES
    (911004, true, clock_timestamp() + interval '2 hours', 1),
    (911005, true, clock_timestamp() + interval '2 hours', 1);
SELECT public.prepare_test_captain(911004,'delivery');
UPDATE fulfillment.captains SET service='delivery' WHERE person_id=911005;

-- Place a safety hold on captain 911005's selected vehicle.
INSERT INTO fulfillment.registered_vehicles(id, captain_person_id, vehicle_type, plate_number, make_model, color, verification_state, revision, identity_revision)
OVERRIDING SYSTEM VALUE VALUES
    (911050, 911005, 'motorcycle', 'PEAK-HOLD-1', 'Test Bike', 'Black', 'pending', 1, 1);
INSERT INTO fulfillment.vehicle_registry_selections(captain_person_id, vehicle_id, revision)
VALUES (911005, 911050, 1);
INSERT INTO fulfillment.registered_vehicle_holds(vehicle_id, identity_revision, reason, return_conditions, placed_by)
VALUES (911050, 1, 'brake inspection required', 'pass brake test', 911001);

INSERT INTO geography.cities(id, country_code, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES (911091, 'YE', 'Sanaa', true, 1, 911001);
INSERT INTO geography.service_areas(id, city_id, name, active, revision, created_by) OVERRIDING SYSTEM VALUE VALUES (911091, 911091, 'Sabeen', true, 1, 911001);

SET session_replication_role = replica;
INSERT INTO commerce.orders(
    id, request_id, customer_person_id, store_id, status, currency, total_minor, revision,
    handover_method, delivery_source, delivery_service_area_id, delivery_city_name, delivery_service_area_name,
    delivery_address, recipient_name
) OVERRIDING SYSTEM VALUE VALUES
    (911101, '00000000-0000-4000-8000-000000911101', 911003, 911002, 'ready', 'YER', 1000, 1, 'delivery', 'bthwani', 911091, 'Sanaa', 'Sabeen', 'Peak Addr 1', 'Cust 1'),
    (911102, '00000000-0000-4000-8000-000000911102', 911003, 911002, 'ready', 'YER', 1100, 1, 'delivery', 'bthwani', 911091, 'Sanaa', 'Sabeen', 'Peak Addr 2', 'Cust 2'),
    (911103, '00000000-0000-4000-8000-000000911103', 911003, 911002, 'ready', 'YER', 1200, 1, 'delivery', 'bthwani', 911091, 'Sanaa', 'Sabeen', 'Peak Addr 3', 'Cust 3'),
    (911104, '00000000-0000-4000-8000-000000911104', 911003, 911002, 'ready', 'YER', 1300, 1, 'delivery', 'bthwani', 911091, 'Sanaa', 'Sabeen', 'Peak Addr 4', 'Cust 4');

INSERT INTO commerce.orders(id, request_id, customer_person_id, store_id, status, currency, total_minor, revision, handover_method)
OVERRIDING SYSTEM VALUE VALUES
    (911105, '00000000-0000-4000-8000-000000911105', 911003, 911002, 'ready', 'YER', 1000, 1, 'pickup');

INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor) VALUES
    (911101, 'order_hold:911101', 'order_hold', 911101, 'YER', 1000),
    (911102, 'order_hold:911102', 'order_hold', 911102, 'YER', 1100),
    (911103, 'order_hold:911103', 'order_hold', 911103, 'YER', 1200),
    (911104, 'order_hold:911104', 'order_hold', 911104, 'YER', 1300);

INSERT INTO fulfillment.deliveries(order_id, stage, offer_expires_at) VALUES
    (911101, 'offered', clock_timestamp() + interval '5 minutes'),
    (911102, 'offered', clock_timestamp() + interval '5 minutes'),
    (911103, 'offered', clock_timestamp() + interval '5 minutes'),
    (911104, 'offered', clock_timestamp() + interval '5 minutes');
SET session_replication_role = origin;

DO $test$
DECLARE
    res jsonb;
    rev bigint;
    code2 text;
    stage1 text;
    stage2 text;
BEGIN
    -- Non-operator rejected
    res := fulfillment.list_operator_peak_dispatch_candidates('00000000-0000-4000-8000-000000911003', 911101);
    IF res <> '403'::jsonb THEN RAISE EXCEPTION 'Expected 403 for non-operator candidates, got %', res; END IF;
    res := fulfillment.list_operator_peak_dispatch_candidates('00000000-0000-4000-8000-000000911001', 911105);
    IF res <> '409'::jsonb THEN RAISE EXCEPTION 'Expected 409 for pickup candidates, got %', res; END IF;
    res := fulfillment.operator_assign_peak_delivery('00000000-0000-4000-8000-000000911003', 911101, 1, 911004, 'peak load');
    IF res <> '403'::jsonb THEN RAISE EXCEPTION 'Expected 403 for non-operator assign, got %', res; END IF;

    -- Held-vehicle captain excluded from candidates and rejected
    res := fulfillment.list_operator_peak_dispatch_candidates('00000000-0000-4000-8000-000000911001', 911101);
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(res->'candidates') c WHERE (c->>'captainId')::bigint = 911005) THEN
        RAISE EXCEPTION 'Held-vehicle captain must be excluded from candidates: %', res;
    END IF;
    res := fulfillment.operator_assign_peak_delivery('00000000-0000-4000-8000-000000911001', 911101, 1, 911005, 'peak load');
    IF res <> '409'::jsonb THEN RAISE EXCEPTION 'Expected 409 for held-vehicle captain, got %', res; END IF;

    -- Normal Captain self-claim succeeds for order 1
    rev := fulfillment.transition_with_vehicle('00000000-0000-4000-8000-000000911004', 911101, 1, 'claim', NULL, NULL, NULL, NULL);
    IF rev <> 2 THEN RAISE EXCEPTION 'Expected claim rev 2 on order 1, got %', rev; END IF;

    -- Default single-order rule preserved on normal Captain self-claim for order 2
    rev := fulfillment.transition_with_vehicle('00000000-0000-4000-8000-000000911004', 911102, 1, 'claim', NULL, NULL, NULL, NULL);
    IF rev <> -1 THEN RAISE EXCEPTION 'Expected normal 2nd claim blocked (-1), got %', rev; END IF;

    -- Operator peak-assigns order 2 (activeDeliveries = 2)
    res := fulfillment.operator_assign_peak_delivery('00000000-0000-4000-8000-000000911001', 911102, 1, 911004, 'ضغط ذروة في منطقة السبعين');
    IF (res->>'peakOverride')::boolean IS NOT TRUE OR (res->>'activeDeliveries')::int <> 2 OR res->>'revision' <> '2' THEN
        RAISE EXCEPTION 'Unexpected peak assign #2 result: %', res;
    END IF;

    -- Idempotent replay returns same result
    res := fulfillment.operator_assign_peak_delivery('00000000-0000-4000-8000-000000911001', 911102, 1, 911004, 'ضغط ذروة في منطقة السبعين');
    IF (res->>'peakOverride')::boolean IS NOT TRUE OR res->>'revision' <> '2' THEN
        RAISE EXCEPTION 'Unexpected idempotent replay result: %', res;
    END IF;

    -- Operator peak-assigns order 3 (activeDeliveries = 3)
    res := fulfillment.operator_assign_peak_delivery('00000000-0000-4000-8000-000000911001', 911103, 1, 911004, 'ضغط ذروة إضافي');
    IF (res->>'activeDeliveries')::int <> 3 THEN
        RAISE EXCEPTION 'Unexpected peak assign #3 result: %', res;
    END IF;

    -- 4th active delivery is rejected (hard safety cap = 3)
    res := fulfillment.operator_assign_peak_delivery('00000000-0000-4000-8000-000000911001', 911104, 1, 911004, 'محاولة تجاوز السقف');
    IF res <> '409'::jsonb THEN RAISE EXCEPTION 'Expected 409 on 4th active delivery, got %', res; END IF;

    -- Independent custody & delivery completion for order 2 leaves order 1 untouched
    rev := fulfillment.transition_with_vehicle('00000000-0000-4000-8000-000000911002', 911102, 2, 'authorize', 911002, NULL, NULL, NULL);
    IF rev <> 3 THEN RAISE EXCEPTION 'Expected authorize rev 3 on order 2, got %', rev; END IF;
    rev := fulfillment.transition_with_vehicle('00000000-0000-4000-8000-000000911004', 911102, 3, 'pickup', NULL, NULL, NULL, NULL);
    IF rev <> 4 THEN RAISE EXCEPTION 'Expected pickup rev 4 on order 2, got %', rev; END IF;
    SELECT handoff_code INTO code2 FROM fulfillment.deliveries WHERE order_id = 911102;
    rev := fulfillment.transition_with_vehicle('00000000-0000-4000-8000-000000911003', 911102, 4, 'receive', NULL, NULL, NULL, NULL);
    IF rev <> 5 THEN RAISE EXCEPTION 'Expected receive rev 5 on order 2, got %', rev; END IF;

    SELECT stage INTO stage1 FROM fulfillment.deliveries WHERE order_id = 911101;
    SELECT stage INTO stage2 FROM fulfillment.deliveries WHERE order_id = 911102;
    IF stage1 <> 'assigned' OR stage2 <> 'delivered' THEN
        RAISE EXCEPTION 'Expected independent stages (assigned/delivered), got % / %', stage1, stage2;
    END IF;

    -- Only the completed, received delivery is rateable, with the final Captain.
    res:=discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911102,4,NULL);
    IF res IS DISTINCT FROM '{"orderId":911102,"eligible":true,"score":4,"revision":"1"}'::jsonb
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911102,4,NULL) IS DISTINCT FROM res
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911102,2,NULL)<>'409'::jsonb
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911005',911102,4,NULL)<>'404'::jsonb
      OR discovery.captain_delivery_rating('00000000-0000-4000-8000-000000911005',911102)<>'404'::jsonb
      OR discovery.captain_delivery_rating('00000000-0000-4000-8000-000000911004',911102)
        IS DISTINCT FROM '{"orderId":911102,"score":4}'::jsonb
    THEN RAISE EXCEPTION 'Delivery rating ownership or replay failed: %',res; END IF;
    res:=discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911102,2,1);
    IF res->>'revision' IS DISTINCT FROM '2' OR res->>'score' IS DISTINCT FROM '2'
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911102,2,1) IS DISTINCT FROM res
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911102,5,1)<>'409'::jsonb
      OR discovery.captain_delivery_rating('00000000-0000-4000-8000-000000911004',911102)->>'score' IS DISTINCT FROM '2'
      OR (SELECT score FROM discovery.delivery_rating_history WHERE order_id=911102 AND revision=1) IS DISTINCT FROM 4
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911101,4,NULL)<>'409'::jsonb
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911105,4,NULL)<>'409'::jsonb
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911102,6,NULL)<>'400'::jsonb
    THEN RAISE EXCEPTION 'Delivery rating edit or eligibility failed: %',res; END IF;
    -- A completed status without receipt evidence cannot establish eligibility.
    PERFORM set_config('session_replication_role','replica',true);
    UPDATE commerce.orders SET status='completed' WHERE id=911105;
    DELETE FROM fulfillment.events WHERE order_id=911102 AND action='receive';
    PERFORM set_config('session_replication_role','origin',true);
    IF discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911105,4,NULL)<>'409'::jsonb
      OR discovery.order_delivery_rating('00000000-0000-4000-8000-000000911003',911102,NULL,NULL)->>'eligible'
         IS DISTINCT FROM 'false'
      OR discovery.captain_delivery_rating('00000000-0000-4000-8000-000000911004',911102)<>'404'::jsonb
    THEN RAISE EXCEPTION 'Pickup or missing receipt proof was rateable'; END IF;
END;
$test$;

ROLLBACK;
