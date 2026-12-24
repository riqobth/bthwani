-- +goose Up
-- Return success only for a hold that is still in escrow.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    idem_key text;
    existing_id bigint;
    cust_acc bigint;
    escrow_acc bigint;
    cust_bal bigint;
    new_entry_id bigint;
BEGIN
    SELECT o.* INTO ord
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    idem_key := 'order_hold:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- A historical hold is not an active hold after release or settlement.
        -- The order lock serializes this decision with cancellation and settlement.
        IF ord.status IN ('cancelled','rejected') OR EXISTS (
            SELECT FROM finance.journal_entries
            WHERE idempotency_key IN ('order_release:' || target_order::text,
                                      'order_settle:' || target_order::text)
        ) THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

    IF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order AND mode='cash') OR
       EXISTS (SELECT FROM finance.order_commission_terms t JOIN finance.store_agreement_versions v
               ON v.id=t.agreement_version_id WHERE t.order_id=target_order AND v.payment_mode='cash')
    THEN RETURN -1; END IF;
    IF ord.total_minor = 0 OR NOT EXISTS (SELECT FROM finance.order_commission_terms WHERE order_id = target_order) OR
       ord.status NOT IN ('pending', 'accepted', 'ready') THEN
        RETURN -1;
    END IF;

    cust_acc := finance.ensure_account('customer', ord.customer_person_id, 'available', ord.currency);
    escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (cust_acc, escrow_acc) ORDER BY id FOR UPDATE;

    SELECT balance_minor INTO cust_bal FROM finance.accounts WHERE id = cust_acc;
    IF cust_bal < ord.total_minor THEN
        RETURN -3;
    END IF;

    new_entry_id := finance.next_entry(idem_key, 'order_hold', target_order, ord.currency, ord.total_minor);
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, cust_acc, -ord.total_minor),
        (new_entry_id, escrow_acc, ord.total_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = cust_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + ord.total_minor WHERE id = escrow_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves all immutable financial evidence.
