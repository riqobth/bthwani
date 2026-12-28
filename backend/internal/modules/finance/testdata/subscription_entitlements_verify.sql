BEGIN;

DO $$
DECLARE
    op_subject uuid := '00000000-0000-4000-8000-000000909881';
    op_person bigint := 909881;
    op_id bigint := 909881;
    non_op_subject uuid := '00000000-0000-4000-8000-000000902003';
    request_id uuid := gen_random_uuid();
    sub_json jsonb;
    sub_id bigint;
    inv_id bigint;
    res jsonb;
    journal_before bigint;
    journal_after bigint;
BEGIN
    SELECT count(*) INTO journal_before FROM finance.journal_entries;

    INSERT INTO identity.people(id) VALUES (op_person)
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO identity.identity_links(provider_subject, person_id)
    VALUES (op_subject, op_person)
    ON CONFLICT (provider_subject) DO NOTHING;
    INSERT INTO operators.operators(id, person_id, state)
    VALUES (op_id, op_person, 'active')
    ON CONFLICT (id) DO NOTHING;

    -- Non-operator cannot list or create subscriptions.
    IF finance.list_service_subscriptions(non_op_subject, 10) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator list';
    END IF;
    IF finance.create_service_subscription(non_op_subject, gen_random_uuid(), 'store', 902002, 'pro', 'Pro', 'YER', 10000, 7) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator create';
    END IF;

    -- Validation checks.
    IF finance.create_service_subscription(op_subject, gen_random_uuid(), 'store', 902002, 'BAD!', 'Pro', 'YER', 10000, 7) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for invalid plan code';
    END IF;
    IF finance.create_service_subscription(op_subject, gen_random_uuid(), 'store', 902002, 'pro', 'Pro', 'YER', 10000, 0) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for grace days 0';
    END IF;

    -- Create subscription: entitlement active, invoice open.
    sub_json := finance.create_service_subscription(op_subject, request_id, 'store', 902002, 'merchant_pro', 'باقة التاجر التجريبية', 'YER', 500000, 7);
    IF (sub_json->>'entitlementState') <> 'active'
       OR (sub_json->>'entitlementActive')::boolean IS NOT TRUE
       OR (sub_json->'invoices'->0->>'invoiceState') <> 'open' THEN
        RAISE EXCEPTION 'unexpected create result: %', sub_json;
    END IF;
    res := finance.create_service_subscription(op_subject, request_id, 'store', 902002, 'merchant_pro', 'باقة التاجر التجريبية', 'YER', 500000, 7);
    IF (res->>'id') IS DISTINCT FROM (sub_json->>'id') THEN RAISE EXCEPTION 'subscription replay failed'; END IF;
    IF finance.create_service_subscription(op_subject, request_id, 'store', 902002, 'merchant_pro', 'باقة التاجر التجريبية', 'YER', 500001, 7)
       IS DISTINCT FROM '409'::jsonb THEN RAISE EXCEPTION 'changed subscription replay accepted'; END IF;
    sub_id := (sub_json->>'id')::bigint;
    inv_id := (sub_json->'invoices'->0->>'id')::bigint;

    -- Mark invoice past_due: entitlement MUST stay active during announced grace period.
    res := finance.mark_subscription_invoice_past_due(op_subject, inv_id, 'فشل التحصيل التجريبي');
    IF (res->>'entitlementState') <> 'grace_period'
       OR (res->>'entitlementActive')::boolean IS NOT TRUE
       OR (res->>'graceEndsAt') IS NULL
       OR (res->'invoices'->0->>'invoiceState') <> 'past_due' THEN
        RAISE EXCEPTION 'past_due must keep entitlement active in grace_period: %', res;
    END IF;

    -- Double past_due returns 409.
    IF finance.mark_subscription_invoice_past_due(op_subject, inv_id, 'سبب مكرر') <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on second past_due';
    END IF;

    -- Cannot suspend before grace period ends (must return 409).
    IF finance.suspend_expired_grace_subscription(op_subject, sub_id, (res->>'revision')::integer) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 when suspending before grace expiry';
    END IF;

    -- Paying a past_due invoice restores active entitlement and clears graceEndsAt.
    res := finance.mark_subscription_invoice_paid(op_subject, inv_id);
    IF (res->>'entitlementState') <> 'active'
       OR (res->>'entitlementActive')::boolean IS NOT TRUE
       OR jsonb_typeof(res->'graceEndsAt') <> 'null'
       OR (res->'invoices'->0->>'invoiceState') <> 'paid' THEN
        RAISE EXCEPTION 'paid invoice must restore active entitlement: %', res;
    END IF;

    -- Second subscription: simulate elapsed grace period and confirm suspension succeeds.
    sub_json := finance.create_service_subscription(op_subject, gen_random_uuid(), 'customer', 902001, 'delivery_pass', 'باقة توصيل تجريبية', 'YER', 100000, 3);
    res := finance.list_service_subscriptions(op_subject, 1);
    IF (res->0->>'id')::bigint IS DISTINCT FROM (sub_json->>'id')::bigint THEN
        RAISE EXCEPTION 'expected newest subscription on first page';
    END IF;
    res := finance.list_service_subscriptions(op_subject, 1, (sub_json->>'id')::bigint);
    IF jsonb_array_length(res) IS DISTINCT FROM 1 OR (res->0->>'id')::bigint >= (sub_json->>'id')::bigint THEN
        RAISE EXCEPTION 'expected older subscription on next page';
    END IF;
    IF finance.list_service_subscriptions(op_subject, 1, 0) IS DISTINCT FROM '400'::jsonb THEN
        RAISE EXCEPTION 'expected invalid cursor rejection';
    END IF;
    sub_id := (sub_json->>'id')::bigint;
    inv_id := (sub_json->'invoices'->0->>'id')::bigint;
    res := finance.mark_subscription_invoice_past_due(op_subject, inv_id, 'انتهت محاولة التجديد');
    UPDATE finance.service_subscriptions
    SET grace_ends_at = clock_timestamp() - interval '1 minute'
    WHERE id = sub_id;

    -- Wrong revision returns 409.
    IF finance.suspend_expired_grace_subscription(op_subject, sub_id, 999) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 for stale revision';
    END IF;

    res := finance.suspend_expired_grace_subscription(op_subject, sub_id, (res->>'revision')::integer);
    IF (res->>'entitlementState') <> 'suspended'
       OR (res->>'entitlementActive')::boolean IS NOT FALSE THEN
        RAISE EXCEPTION 'expected suspended after grace expiry: %', res;
    END IF;

    -- No commercial journal entry mutated.
    SELECT count(*) INTO journal_after FROM finance.journal_entries;
    IF journal_after <> journal_before THEN
        RAISE EXCEPTION 'subscription entitlement records must not mutate finance.journal_entries';
    END IF;
END;
$$;

ROLLBACK;
