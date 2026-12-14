-- +goose Up
-- Preserve legacy postings exactly; NULL denotes an unrecorded historical rate.
-- This is settlement input evidence, not a Store commercial agreement or new policy.
ALTER TABLE finance.journal_entries
    ADD COLUMN settled_commission_bps integer
    CHECK (settled_commission_bps IS NULL OR
           (reference_type = 'order_settle' AND settled_commission_bps BETWEEN 0 AND 5000));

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
    WHERE so.store_id = target_store;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT EXISTS (
        SELECT 1 FROM identity.identity_links l
        JOIN operators.operators op ON op.person_id = l.person_id
        WHERE l.provider_subject = subject AND op.state = 'active'
    ) INTO is_op;

    IF NOT is_op AND NOT EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
    ) THEN
        RETURN 0;
    END IF;

    idem_key := 'order_settle:' || target_order::text;
    SELECT id, settled_commission_bps INTO existing_id, existing_bps
    FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- Legacy postings do not prove the exact requested rate; never infer it.
        IF existing_bps IS DISTINCT FROM commission_bps THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

    IF ord.status <> 'completed' OR
       NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text) OR
       EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || target_order::text) THEN
        RETURN -1;
    END IF;

    fee := trunc((ord.total_minor::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := ord.total_minor - fee;

    escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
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
CREATE OR REPLACE FUNCTION finance.settle_order_by_policy(operator_subject uuid, target_order bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    target_store bigint;
    bps integer;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    SELECT ord.store_id INTO target_store
    FROM commerce.orders ord
    WHERE ord.id = target_order FOR UPDATE OF ord;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- A policy retry is a readback of the committed operation, not a new
    -- evaluation of the mutable preview policy. Share the order lock with
    -- the explicit settlement path before resolving the rate.
    SELECT settled_commission_bps INTO bps FROM finance.journal_entries
    WHERE idempotency_key = 'order_settle:' || target_order::text;
    IF FOUND THEN
        IF bps IS NULL THEN RETURN -1; END IF;
        RETURN finance.settle_completed_order(operator_subject, target_store, target_order, bps);
    END IF;

    SELECT COALESCE(sc.commission_bps, 500)::integer INTO bps
    FROM merchants.stores s
    LEFT JOIN finance.store_commissions sc ON sc.store_id = s.id
    WHERE s.id = target_store;

    RETURN finance.settle_completed_order(operator_subject, target_store, target_order, bps);
END;
$$;
-- +goose StatementEnd
