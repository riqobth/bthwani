-- Verify fulfillment external delivery invariants, authorization, idempotency,
-- consent confirmation, revision fencing, cancellation, and absence of any
-- goods-value column. All changes roll back.
BEGIN;

INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (930101), (930102)
ON CONFLICT (id) DO NOTHING;
INSERT INTO identity.identity_links(provider_subject, person_id)
VALUES
    ('00000000-0000-4000-8000-000000930101', 930101),
    ('00000000-0000-4000-8000-000000930102', 930102)
ON CONFLICT (provider_subject) DO NOTHING;
INSERT INTO merchants.merchants(id, person_id, state) OVERRIDING SYSTEM VALUE
VALUES (930101, 930101, 'active')
ON CONFLICT (id) DO NOTHING;
INSERT INTO merchants.stores(id, name) OVERRIDING SYSTEM VALUE
VALUES (930101, 'متجر اختبار التوصيل الخارجي')
ON CONFLICT (id) DO NOTHING;
INSERT INTO merchants.store_owners(store_id, merchant_id)
VALUES (930101, 930101)
ON CONFLICT DO NOTHING;
INSERT INTO identity.store_access_grants(person_id, store_id, revoked_at)
VALUES (930101, 930101, NULL);

DO $test$
DECLARE
    owner_subject uuid := '00000000-0000-4000-8000-000000930101';
    other_subject uuid := '00000000-0000-4000-8000-000000930102';
    target_store bigint := 930101;
    req1 uuid := '00000000-0000-4000-8000-000000930201';
    req2 uuid := '00000000-0000-4000-8000-000000930202';
    res jsonb;
    replay jsonb;
    delivery_id bigint;
    event_count integer;
BEGIN
    -- Strict invariant: no goods-value column exists on external_delivery_requests.
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'fulfillment'
          AND table_name = 'external_delivery_requests'
          AND column_name ILIKE '%goods%value%'
    ) THEN
        RAISE EXCEPTION 'external_delivery_requests must not contain a goods-value column';
    END IF;

    -- Non-owner cannot quote.
    IF fulfillment.quote_external_delivery(
        other_subject, req1, target_store, NULL,
        'صنعاء', 'شارع الزبيري', 'أحمد علي', '770001122',
        'حي حدة', 15.322, 44.191, 2500, 'YER'
    ) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-owner quote';
    END IF;

    -- Validation: mismatched coordinates and short phone rejected.
    IF fulfillment.quote_external_delivery(
        owner_subject, req1, target_store, NULL,
        'صنعاء', 'شارع الزبيري', 'أحمد علي', '770001122',
        'حي حدة', 15.322, NULL, 2500, 'YER'
    ) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for unpaired coordinates';
    END IF;

    IF fulfillment.quote_external_delivery(
        owner_subject, req1, target_store, NULL,
        'صنعاء', 'شارع الزبيري', 'أحمد علي', '123',
        'حي حدة', NULL, NULL, 2500, 'YER'
    ) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for short phone';
    END IF;

    -- Store owner quote computes fee: 500 + ceil(2500/1000)*100 = 800.
    res := fulfillment.quote_external_delivery(
        owner_subject, req1, target_store, NULL,
        'صنعاء', 'شارع الزبيري', 'أحمد علي', '770001122',
        'حي حدة', 15.322, 44.191, 2500, 'YER'
    );
    delivery_id := (res->>'id')::bigint;
    IF res->>'state' IS DISTINCT FROM 'quoted'
       OR (res->>'revision')::bigint <> 1
       OR (res->>'quotedFeeMinor')::bigint <> 800
       OR (res->>'consentConfirmed')::boolean IS NOT FALSE
       OR res->>'pickupStoreName' IS DISTINCT FROM 'متجر اختبار التوصيل الخارجي' THEN
        RAISE EXCEPTION 'unexpected quote result: %', res;
    END IF;

    -- Idempotent replay with identical payload returns the same record.
    replay := fulfillment.quote_external_delivery(
        owner_subject, req1, target_store, 'متجر اختبار التوصيل الخارجي',
        'صنعاء', 'شارع الزبيري', 'أحمد علي', '770001122',
        'حي حدة', 15.322, 44.191, 2500, 'YER'
    );
    IF replay IS DISTINCT FROM res THEN
        RAISE EXCEPTION 'quote replay mismatch: % vs %', replay, res;
    END IF;

    -- Conflicting replay with same request_id returns 409.
    IF fulfillment.quote_external_delivery(
        owner_subject, req1, target_store, 'متجر اختبار التوصيل الخارجي',
        'صنعاء', 'شارع الزبيري', 'أحمد علي', '770001122',
        'حي حدة', 15.322, 44.191, 3500, 'YER'
    ) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 for conflicting quote replay';
    END IF;

    -- Zero distance fee = 500.
    replay := fulfillment.quote_external_delivery(
        owner_subject, req2, target_store, NULL,
        'صنعاء', 'شارع الزبيري', 'خالد سعيد', '770003344',
        'جولة عصر', NULL, NULL, 0, 'YER'
    );
    IF (replay->>'quotedFeeMinor')::bigint <> 500 THEN
        RAISE EXCEPTION 'expected base fee 500 for 0m, got %', replay;
    END IF;

    -- Non-owner cannot read, confirm, or cancel.
    IF fulfillment.read_external_delivery(other_subject, delivery_id, target_store) <> '403'::jsonb
       OR fulfillment.confirm_external_delivery(other_subject, delivery_id, target_store, 1, true) <> '403'::jsonb
       OR fulfillment.cancel_external_delivery(other_subject, delivery_id, target_store, 1, 'x') <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-owner read/confirm/cancel';
    END IF;

    -- Confirm requires explicit consent.
    IF fulfillment.confirm_external_delivery(owner_subject, delivery_id, target_store, 1, false) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 when consentConfirmed is false';
    END IF;

    -- Stale revision confirm returns 409.
    IF fulfillment.confirm_external_delivery(owner_subject, delivery_id, target_store, 99, true) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 for stale revision on confirm';
    END IF;

    -- Confirm with matching revision and explicit consent.
    res := fulfillment.confirm_external_delivery(owner_subject, delivery_id, target_store, 1, true);
    IF res->>'state' IS DISTINCT FROM 'confirmed'
       OR (res->>'revision')::bigint <> 2
       OR (res->>'consentConfirmed')::boolean IS NOT TRUE
       OR res->>'consentConfirmedAt' IS NULL THEN
        RAISE EXCEPTION 'unexpected confirm result: %', res;
    END IF;

    -- Stale revision cancel returns 409.
    IF fulfillment.cancel_external_delivery(owner_subject, delivery_id, target_store, 1, 'stale') <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 for stale revision on cancel';
    END IF;

    -- Cancel with current revision and reason.
    res := fulfillment.cancel_external_delivery(owner_subject, delivery_id, target_store, 2, 'طلب العميل الإلغاء');
    IF res->>'state' IS DISTINCT FROM 'cancelled'
       OR (res->>'revision')::bigint <> 3
       OR res->>'cancelReason' IS DISTINCT FROM 'طلب العميل الإلغاء' THEN
        RAISE EXCEPTION 'unexpected cancel result: %', res;
    END IF;

    -- Double cancel returns 409.
    IF fulfillment.cancel_external_delivery(owner_subject, delivery_id, target_store, 3, 'again') <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on double cancel';
    END IF;

    -- Immutable audit trail has 3 events: quoted(1), confirmed(2), cancelled(3).
    SELECT count(*) INTO event_count
    FROM fulfillment.external_delivery_events
    WHERE delivery_request_id = delivery_id;
    IF event_count <> 3 THEN
        RAISE EXCEPTION 'expected 3 external delivery events, got %', event_count;
    END IF;
END;
$test$;

ROLLBACK;
