-- +goose Up
-- Finance owns the evidence that a wallet or cash order was actually settled.
-- Zero-value orders and risk review require separate policy decisions.
-- +goose StatementBegin
-- Shared by settlement and evidence readback. Keep cash custody, wallet holds,
-- and release checks at Finance's single payment-source authority.
CREATE FUNCTION finance.order_payment_source(target_order bigint)
RETURNS text LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    cash_handed_over boolean;
    platform_collected boolean;
    has_hold boolean;
BEGIN
    SELECT * INTO ord FROM commerce.orders WHERE id=target_order;
    IF NOT FOUND OR ord.total_minor<=0 THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:' || target_order::text)
    THEN RETURN NULL; END IF;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.journal_entries collected ON collected.id=c.collect_entry_id
          AND collected.reference_type='cod_collect' AND collected.reference_id=target_order
          AND collected.currency=ord.currency AND collected.amount_minor=ord.total_minor
        JOIN finance.journal_entries handed ON handed.id=c.handover_entry_id
          AND handed.reference_type='cod_handover' AND handed.reference_id=target_order
          AND handed.currency=ord.currency AND handed.amount_minor=ord.total_minor
        WHERE c.order_id=target_order AND c.store_id=ord.store_id
          AND c.status='handed_over' AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
    ) INTO cash_handed_over;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.cod_reservations r ON r.order_id=c.order_id AND r.captain_person_id=c.captain_person_id
          AND r.state='collected' AND r.currency=c.currency AND r.amount_minor=c.amount_minor
        JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
          AND e.reference_id=c.order_id AND e.currency=c.currency AND e.amount_minor=c.amount_minor
        WHERE c.order_id=target_order AND c.store_id=ord.store_id AND c.status='collected'
          AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
          AND finance.platform_cash_selected(target_order)
    ) INTO platform_collected;

    SELECT EXISTS (SELECT FROM finance.journal_entries
                   WHERE idempotency_key='order_hold:' || target_order::text) INTO has_hold;
    IF cash_handed_over OR platform_collected THEN
        IF has_hold THEN RETURN NULL; END IF;
        RETURN 'cash';
    END IF;
    IF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order)
       OR EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order) THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:' || target_order::text
               AND reference_type='order_hold' AND reference_id=target_order
               AND currency=ord.currency AND amount_minor=ord.total_minor) THEN
        RETURN 'wallet';
    END IF;
    RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_payment_source(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.settle_completed_order(
    subject uuid,
    target_store bigint,
    target_order bigint,
    commission_bps integer
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    owner_merchant bigint;
    is_op boolean;
    idem_key text;
    existing_id bigint;
    existing_bps integer;
    fee bigint;
    merchant_net bigint;
    escrow_acc bigint;
    merch_acc bigint;
    rev_acc bigint;
    new_entry_id bigint;
    payment_source text;
BEGIN
    IF commission_bps IS NULL OR commission_bps < 0 OR commission_bps > 5000 THEN
        RETURN -3;
    END IF;

    SELECT o.* INTO ord
    FROM commerce.orders o
    WHERE o.id = target_order AND o.store_id = target_store
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT so.merchant_id INTO owner_merchant
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE so.store_id = target_store
    FOR SHARE OF so, m;
    IF NOT FOUND THEN RETURN 0; END IF;

    PERFORM 1 FROM identity.identity_links l
    JOIN operators.operators op ON op.person_id = l.person_id
    WHERE l.provider_subject = subject AND op.state = 'active'
    FOR SHARE OF l, op;
    is_op := FOUND;

    IF NOT is_op THEN
        PERFORM 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
        FOR SHARE OF so, m, l, g;
        IF NOT FOUND THEN RETURN 0; END IF;
    END IF;

    idem_key := 'order_settle:' || target_order::text;
    SELECT id, settled_commission_bps INTO existing_id, existing_bps
    FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- Legacy postings do not prove the exact requested rate; never infer it.
        IF existing_bps IS DISTINCT FROM commission_bps THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

    payment_source := finance.order_payment_source(target_order);
    IF payment_source IS NULL OR ord.status <> 'completed' OR
       NOT EXISTS (SELECT FROM finance.order_commission_terms t
                   WHERE t.order_id=target_order AND t.commission_bps=settle_completed_order.commission_bps)
    THEN RETURN -1; END IF;

    fee := trunc((ord.total_minor::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := ord.total_minor - fee;

    IF payment_source='cash' THEN
        escrow_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    ELSE
        escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
    END IF;
    merch_acc := finance.ensure_account('merchant', owner_merchant, 'available', ord.currency);
    IF fee > 0 THEN
        rev_acc := finance.ensure_account('platform', 0, 'revenue', ord.currency);
    END IF;

    PERFORM id FROM finance.accounts WHERE id = ANY(ARRAY[escrow_acc, merch_acc, rev_acc]) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'order_settle', target_order, ord.currency, ord.total_minor);
    -- The receipt and its exact input are committed with the same postings.
    UPDATE finance.journal_entries SET settled_commission_bps = commission_bps
    WHERE id = new_entry_id;
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, escrow_acc, -ord.total_minor),
        (new_entry_id, merch_acc, merchant_net);
    IF fee > 0 THEN
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, rev_acc, fee);
        UPDATE finance.accounts SET balance_minor = balance_minor + fee WHERE id = rev_acc;
    END IF;

    UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = escrow_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + merchant_net WHERE id = merch_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.has_verified_order_payment(target_order bigint)
RETURNS boolean LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
    SELECT EXISTS (
        SELECT FROM commerce.orders o
        JOIN finance.journal_entries s ON s.idempotency_key='order_settle:' || o.id::text
          AND s.reference_type='order_settle' AND s.reference_id=o.id
          AND s.currency=o.currency AND s.amount_minor=o.total_minor
        WHERE o.id=target_order AND finance.order_payment_source(o.id) IS NOT NULL
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.has_verified_order_payment(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_qualification(subject uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object(
        'verifiedSuccessfulOrderCount', totals.verified_count,
        'requiresReview', CASE WHEN totals.verified_count = 3 THEN false ELSE EXISTS (
            SELECT FROM commerce.orders o
            WHERE o.customer_person_id=c.person_id AND o.status='completed'
              AND NOT finance.has_verified_order_payment(o.id)
        ) END
    )
    FROM identity.identity_links c
    CROSS JOIN LATERAL (
        SELECT count(*)::integer AS verified_count
        FROM (
            SELECT o.id FROM commerce.orders o
            WHERE o.customer_person_id=c.person_id AND o.status='completed'
              AND finance.has_verified_order_payment(o.id)
            LIMIT 3
        ) verified
    ) totals
    WHERE c.provider_subject=subject;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_qualification(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.customer_order_qualification(uuid) TO scope_runtime;

-- +goose Down
-- Preserve settlement evidence during forward recovery.
SELECT 1;
