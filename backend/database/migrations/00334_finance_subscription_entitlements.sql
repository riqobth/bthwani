-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #294: Separate subscription entitlement state from invoice state with
-- an announced grace period (Kill Bill pattern). Past-due invoices NEVER cut
-- entitlement immediately; entitlement stays active until grace_ends_at elapses.
-- Commercial billing and real money collection remain owner-gated (#298); these
-- records track synthetic/contractual entitlement and invoice states without
-- mutating finance.journal_entries or finance.postings.

CREATE TABLE finance.service_subscriptions (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE,
    subscriber_kind text NOT NULL CHECK (subscriber_kind IN ('store', 'customer')),
    subscriber_id bigint NOT NULL CHECK (subscriber_id > 0),
    plan_code text NOT NULL CHECK (
        char_length(plan_code) BETWEEN 2 AND 64
        AND plan_code = btrim(plan_code)
        AND plan_code ~ '^[a-z0-9][a-z0-9_-]*$'
    ),
    plan_label text NOT NULL CHECK (
        char_length(plan_label) BETWEEN 2 AND 120
        AND plan_label = btrim(plan_label)
        AND plan_label !~ '[[:cntrl:]]'
    ),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    price_minor bigint NOT NULL CHECK (price_minor >= 0),
    entitlement_state text NOT NULL CHECK (entitlement_state IN ('active', 'grace_period', 'suspended', 'cancelled')),
    grace_period_days integer NOT NULL CHECK (grace_period_days BETWEEN 1 AND 60),
    current_period_start timestamp with time zone NOT NULL,
    current_period_end timestamp with time zone NOT NULL,
    grace_ends_at timestamp with time zone,
    revision integer NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_by bigint NOT NULL REFERENCES identity.people(id),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT service_subscriptions_period_order CHECK (current_period_end > current_period_start),
    CONSTRAINT service_subscriptions_grace_consistency CHECK (
        (entitlement_state = 'grace_period' AND grace_ends_at IS NOT NULL)
        OR (entitlement_state <> 'grace_period' AND grace_ends_at IS NULL)
    )
);

CREATE INDEX service_subscriptions_subscriber_idx
    ON finance.service_subscriptions (subscriber_kind, subscriber_id, id DESC);

CREATE TABLE finance.subscription_invoices (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    subscription_id bigint NOT NULL REFERENCES finance.service_subscriptions(id),
    period_start timestamp with time zone NOT NULL,
    period_end timestamp with time zone NOT NULL,
    amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    invoice_state text NOT NULL CHECK (invoice_state IN ('open', 'past_due', 'paid', 'void')),
    due_at timestamp with time zone NOT NULL,
    paid_at timestamp with time zone,
    past_due_at timestamp with time zone,
    voided_at timestamp with time zone,
    failure_reason text CHECK (
        failure_reason IS NULL OR (
            char_length(failure_reason) BETWEEN 3 AND 240
            AND failure_reason = btrim(failure_reason)
            AND failure_reason !~ '[[:cntrl:]]'
        )
    ),
    updated_by bigint REFERENCES identity.people(id),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT subscription_invoices_period_order CHECK (period_end > period_start),
    CONSTRAINT subscription_invoices_paid_consistency CHECK (
        (invoice_state = 'paid') = (paid_at IS NOT NULL)
    ),
    CONSTRAINT subscription_invoices_past_due_consistency CHECK (
        (invoice_state = 'past_due') = (past_due_at IS NOT NULL)
    ),
    CONSTRAINT subscription_invoices_void_consistency CHECK (
        (invoice_state = 'void') = (voided_at IS NOT NULL)
    )
);

CREATE INDEX subscription_invoices_subscription_idx
    ON finance.subscription_invoices (subscription_id, id DESC);

-- +goose StatementBegin
CREATE FUNCTION finance.subscription_invoice_json(i finance.subscription_invoices) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', i.id,
        'subscriptionId', i.subscription_id,
        'periodStart', i.period_start,
        'periodEnd', i.period_end,
        'amountMinor', i.amount_minor,
        'currency', i.currency,
        'invoiceState', i.invoice_state,
        'dueAt', i.due_at,
        'paidAt', i.paid_at,
        'pastDueAt', i.past_due_at,
        'voidedAt', i.voided_at,
        'failureReason', i.failure_reason,
        'createdAt', i.created_at,
        'updatedAt', i.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.subscription_invoice_json(i finance.subscription_invoices) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.service_subscription_json(s finance.service_subscriptions) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', s.id,
        'subscriberKind', s.subscriber_kind,
        'subscriberId', s.subscriber_id,
        'planCode', s.plan_code,
        'planLabel', s.plan_label,
        'currency', s.currency,
        'priceMinor', s.price_minor,
        'entitlementState', s.entitlement_state,
        'entitlementActive', (
            s.entitlement_state = 'active'
            OR (s.entitlement_state = 'grace_period' AND s.grace_ends_at IS NOT NULL AND clock_timestamp() < s.grace_ends_at)
        ),
        'gracePeriodDays', s.grace_period_days,
        'currentPeriodStart', s.current_period_start,
        'currentPeriodEnd', s.current_period_end,
        'graceEndsAt', s.grace_ends_at,
        'revision', s.revision,
        'createdAt', s.created_at,
        'updatedAt', s.updated_at,
        'invoices', coalesce((
            SELECT jsonb_agg(finance.subscription_invoice_json(i) ORDER BY i.id DESC)
            FROM finance.subscription_invoices i
            WHERE i.subscription_id = s.id
        ), '[]'::jsonb)
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.service_subscription_json(s finance.service_subscriptions) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.list_service_subscriptions(subject uuid, p_limit integer DEFAULT 30, p_before bigint DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    lim integer := greatest(1, least(coalesce(p_limit, 30), 100));
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_before IS NOT NULL AND p_before < 1 THEN RETURN '400'::jsonb; END IF;

    RETURN coalesce((
        SELECT jsonb_agg(finance.service_subscription_json(s) ORDER BY s.id DESC)
        FROM (
            SELECT * FROM finance.service_subscriptions
            WHERE p_before IS NULL OR id < p_before
            ORDER BY id DESC
            LIMIT lim
        ) s
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_service_subscriptions(subject uuid, p_limit integer, p_before bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_service_subscriptions(subject uuid, p_limit integer, p_before bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.create_service_subscription(subject uuid, p_request_id uuid, p_subscriber_kind text, p_subscriber_id bigint, p_plan_code text, p_plan_label text, p_currency text, p_price_minor bigint, p_grace_period_days integer DEFAULT 7) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    norm_code text := btrim(coalesce(p_plan_code, ''));
    norm_label text := btrim(coalesce(p_plan_label, ''));
    grace_days integer := coalesce(p_grace_period_days, 7);
    s finance.service_subscriptions%ROWTYPE;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_request_id IS NULL OR p_subscriber_kind IS NULL OR p_subscriber_kind NOT IN ('store', 'customer')
       OR p_subscriber_id IS NULL OR p_subscriber_id < 1
       OR char_length(norm_code) NOT BETWEEN 2 AND 64
       OR norm_code !~ '^[a-z0-9][a-z0-9_-]*$'
       OR char_length(norm_label) NOT BETWEEN 2 AND 120
       OR norm_label ~ '[[:cntrl:]]'
       OR p_currency IS NULL OR p_currency !~ '^[A-Z]{3}$'
       OR p_price_minor IS NULL OR p_price_minor < 0
       OR grace_days NOT BETWEEN 1 AND 60 THEN
        RETURN '400'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('finance.service_subscription:' || p_request_id::text, 0));
    SELECT * INTO s FROM finance.service_subscriptions WHERE request_id = p_request_id;
    IF FOUND THEN
        IF s.created_by = actor AND s.subscriber_kind = p_subscriber_kind AND s.subscriber_id = p_subscriber_id
           AND s.plan_code = norm_code AND s.plan_label = norm_label AND s.currency = p_currency
           AND s.price_minor = p_price_minor AND s.grace_period_days = grace_days THEN
            RETURN finance.service_subscription_json(s);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    INSERT INTO finance.service_subscriptions (
        request_id, subscriber_kind, subscriber_id, plan_code, plan_label,
        currency, price_minor, entitlement_state, grace_period_days,
        current_period_start, current_period_end, grace_ends_at,
        revision, created_by, created_at, updated_at
    ) VALUES (
        p_request_id, p_subscriber_kind, p_subscriber_id, norm_code, norm_label,
        p_currency, p_price_minor, 'active', grace_days,
        now_ts, now_ts + interval '30 days', NULL,
        1, actor, now_ts, now_ts
    )
    RETURNING * INTO s;

    INSERT INTO finance.subscription_invoices (
        subscription_id, period_start, period_end, amount_minor, currency,
        invoice_state, due_at, updated_by, created_at, updated_at
    ) VALUES (
        s.id, now_ts, now_ts + interval '30 days', p_price_minor, p_currency,
        'open', now_ts + interval '3 days', actor, now_ts, now_ts
    );

    RETURN finance.service_subscription_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.create_service_subscription(subject uuid, p_request_id uuid, p_subscriber_kind text, p_subscriber_id bigint, p_plan_code text, p_plan_label text, p_currency text, p_price_minor bigint, p_grace_period_days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.create_service_subscription(subject uuid, p_request_id uuid, p_subscriber_kind text, p_subscriber_id bigint, p_plan_code text, p_plan_label text, p_currency text, p_price_minor bigint, p_grace_period_days integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.mark_subscription_invoice_past_due(subject uuid, p_invoice_id bigint, p_failure_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    norm_reason text := btrim(coalesce(p_failure_reason, ''));
    inv finance.subscription_invoices%ROWTYPE;
    s finance.service_subscriptions%ROWTYPE;
    grace_end timestamp with time zone;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_invoice_id IS NULL OR p_invoice_id < 1
       OR char_length(norm_reason) NOT BETWEEN 3 AND 240
       OR norm_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO inv
    FROM finance.subscription_invoices
    WHERE id = p_invoice_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF inv.invoice_state <> 'open' THEN
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO s
    FROM finance.service_subscriptions
    WHERE id = inv.subscription_id
    FOR UPDATE;

    UPDATE finance.subscription_invoices
    SET invoice_state = 'past_due',
        past_due_at = now_ts,
        failure_reason = norm_reason,
        updated_by = actor,
        updated_at = now_ts
    WHERE id = inv.id
    RETURNING * INTO inv;

    -- Decision #294 invariant: marking an invoice past_due NEVER suspends entitlement.
    -- It enters the announced grace period anchored on the later of due_at and now_ts.
    IF s.entitlement_state = 'active' THEN
        grace_end := greatest(inv.due_at, now_ts) + (s.grace_period_days * interval '1 day');
        UPDATE finance.service_subscriptions
        SET entitlement_state = 'grace_period',
            grace_ends_at = grace_end,
            revision = revision + 1,
            updated_at = now_ts
        WHERE id = s.id
        RETURNING * INTO s;
    END IF;

    RETURN finance.service_subscription_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mark_subscription_invoice_past_due(subject uuid, p_invoice_id bigint, p_failure_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.mark_subscription_invoice_past_due(subject uuid, p_invoice_id bigint, p_failure_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.mark_subscription_invoice_paid(subject uuid, p_invoice_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    inv finance.subscription_invoices%ROWTYPE;
    s finance.service_subscriptions%ROWTYPE;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_invoice_id IS NULL OR p_invoice_id < 1 THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO inv
    FROM finance.subscription_invoices
    WHERE id = p_invoice_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF inv.invoice_state NOT IN ('open', 'past_due') THEN
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO s
    FROM finance.service_subscriptions
    WHERE id = inv.subscription_id
    FOR UPDATE;

    UPDATE finance.subscription_invoices
    SET invoice_state = 'paid',
        paid_at = now_ts,
        past_due_at = NULL,
        failure_reason = NULL,
        updated_by = actor,
        updated_at = now_ts
    WHERE id = inv.id
    RETURNING * INTO inv;

    IF s.entitlement_state IN ('grace_period', 'suspended') THEN
        UPDATE finance.service_subscriptions
        SET entitlement_state = 'active',
            grace_ends_at = NULL,
            revision = revision + 1,
            updated_at = now_ts
        WHERE id = s.id
        RETURNING * INTO s;
    END IF;

    RETURN finance.service_subscription_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mark_subscription_invoice_paid(subject uuid, p_invoice_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.mark_subscription_invoice_paid(subject uuid, p_invoice_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.suspend_expired_grace_subscription(subject uuid, p_subscription_id bigint, p_expected_revision integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    s finance.service_subscriptions%ROWTYPE;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_subscription_id IS NULL OR p_subscription_id < 1
       OR p_expected_revision IS NULL OR p_expected_revision < 1 THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO s
    FROM finance.service_subscriptions
    WHERE id = p_subscription_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF s.revision <> p_expected_revision THEN
        RETURN '409'::jsonb;
    END IF;

    -- Decision #294 invariant: cannot cut entitlement before the announced grace period ends.
    IF s.entitlement_state <> 'grace_period' OR s.grace_ends_at IS NULL OR now_ts < s.grace_ends_at THEN
        RETURN '409'::jsonb;
    END IF;

    UPDATE finance.service_subscriptions
    SET entitlement_state = 'suspended',
        grace_ends_at = NULL,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = s.id
    RETURNING * INTO s;

    RETURN finance.service_subscription_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.suspend_expired_grace_subscription(subject uuid, p_subscription_id bigint, p_expected_revision integer) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.suspend_expired_grace_subscription(subject uuid, p_subscription_id bigint, p_expected_revision integer) TO scope_runtime;
