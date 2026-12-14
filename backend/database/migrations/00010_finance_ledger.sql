-- +goose Up
CREATE SCHEMA finance;
CREATE SEQUENCE finance.account_ids MINVALUE 1 MAXVALUE 9007199254740991;
CREATE SEQUENCE finance.entry_ids MINVALUE 1 MAXVALUE 9007199254740991;

CREATE TABLE finance.accounts (
    id bigint PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
    owner_type text NOT NULL CHECK (owner_type IN ('platform', 'customer', 'merchant', 'captain')),
    owner_id bigint NOT NULL CHECK (owner_id >= 0),
    account_kind text NOT NULL CHECK (account_kind IN ('available', 'escrow', 'clearing', 'revenue')),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    balance_minor bigint NOT NULL DEFAULT 0 CHECK (account_kind = 'clearing' OR balance_minor >= 0),
    UNIQUE (owner_type, owner_id, account_kind, currency)
);

CREATE TABLE finance.journal_entries (
    id bigint PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
    idempotency_key text NOT NULL UNIQUE,
    reference_type text NOT NULL CHECK (reference_type IN ('topup', 'order_hold', 'order_release', 'order_settle')),
    reference_id bigint NOT NULL CHECK (reference_id >= 0),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 1 AND 9007199254740991),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE finance.postings (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    entry_id bigint NOT NULL REFERENCES finance.journal_entries(id),
    account_id bigint NOT NULL REFERENCES finance.accounts(id),
    amount_minor bigint NOT NULL CHECK (amount_minor <> 0)
);

CREATE INDEX postings_account_idx ON finance.postings(account_id, id);
CREATE INDEX postings_entry_idx ON finance.postings(entry_id);

GRANT USAGE ON SCHEMA finance TO scope_runtime;

CREATE VIEW finance.customer_wallets AS
    SELECT l.provider_subject, a.id AS account_id, a.currency, a.balance_minor
    FROM finance.accounts a
    JOIN scope_probe.identity_links l ON l.person_id = a.owner_id
    WHERE a.owner_type = 'customer' AND a.account_kind = 'available';
GRANT SELECT ON finance.customer_wallets TO scope_runtime;

CREATE VIEW finance.merchant_wallets AS
    SELECT l.provider_subject, m.id AS merchant_id, a.id AS account_id, a.currency, a.balance_minor
    FROM finance.accounts a
    JOIN merchants.merchants m ON m.id = a.owner_id AND m.state = 'active'
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    WHERE a.owner_type = 'merchant' AND a.account_kind = 'available';
GRANT SELECT ON finance.merchant_wallets TO scope_runtime;

CREATE VIEW finance.entry_summaries AS
    SELECT id AS entry_id, reference_type, reference_id, currency, amount_minor
    FROM finance.journal_entries;
GRANT SELECT ON finance.entry_summaries TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.ensure_account(o_type text, o_id bigint, a_kind text, curr text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    acc_id bigint;
BEGIN
    SELECT id INTO acc_id
    FROM finance.accounts
    WHERE owner_type = o_type AND owner_id = o_id AND account_kind = a_kind AND currency = curr;
    IF FOUND THEN RETURN acc_id; END IF;

    LOOP
        INSERT INTO finance.accounts (id, owner_type, owner_id, account_kind, currency)
        VALUES (nextval('finance.account_ids'), o_type, o_id, a_kind, curr)
        ON CONFLICT DO NOTHING
        RETURNING id INTO acc_id;
        IF FOUND THEN RETURN acc_id; END IF;

        SELECT id INTO acc_id
        FROM finance.accounts
        WHERE owner_type = o_type AND owner_id = o_id AND account_kind = a_kind AND currency = curr;
        IF FOUND THEN RETURN acc_id; END IF;
    END LOOP;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.ensure_account(text,bigint,text,text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.next_entry(idem_key text, ref_type text, ref_id bigint, curr text, amt bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    entry_id bigint;
BEGIN
    LOOP
        INSERT INTO finance.journal_entries (id, idempotency_key, reference_type, reference_id, currency, amount_minor)
        VALUES (nextval('finance.entry_ids'), idem_key, ref_type, ref_id, curr, amt)
        ON CONFLICT (id) DO NOTHING
        RETURNING id INTO entry_id;
        EXIT WHEN FOUND;
    END LOOP;
    RETURN entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.next_entry(text,text,bigint,text,bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.credit_customer_wallet(
    operator_subject uuid,
    target_person bigint,
    request_key uuid,
    credit_amount bigint,
    curr text
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    existing_entry finance.journal_entries%ROWTYPE;
    idem_key text;
    clearing_acc bigint;
    cust_acc bigint;
    new_entry_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM scope_probe.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF credit_amount IS NULL OR credit_amount < 1 OR credit_amount > 9007199254740991 OR
       curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM scope_probe.people WHERE id = target_person FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;

    idem_key := 'topup:' || request_key::text;
    SELECT * INTO existing_entry FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        IF existing_entry.reference_type = 'topup' AND
           existing_entry.reference_id = target_person AND
           existing_entry.currency = curr AND
           existing_entry.amount_minor = credit_amount THEN
            RETURN existing_entry.id;
        END IF;
        RETURN -1;
    END IF;

    clearing_acc := finance.ensure_account('platform', 0, 'clearing', curr);
    cust_acc := finance.ensure_account('customer', target_person, 'available', curr);

    PERFORM id FROM finance.accounts WHERE id IN (clearing_acc, cust_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'topup', target_person, curr, credit_amount);
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, clearing_acc, -credit_amount),
        (new_entry_id, cust_acc, credit_amount);

    UPDATE finance.accounts SET balance_minor = balance_minor - credit_amount WHERE id = clearing_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + credit_amount WHERE id = cust_acc;

    RETURN new_entry_id;
EXCEPTION WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.credit_customer_wallet(uuid,bigint,uuid,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.credit_customer_wallet(uuid,bigint,uuid,bigint,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid)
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
    JOIN scope_probe.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    idem_key := 'order_hold:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN RETURN existing_id; END IF;

    IF ord.status NOT IN ('pending', 'accepted', 'ready') THEN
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
REVOKE ALL ON FUNCTION finance.hold_order_payment(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.hold_order_payment(uuid,bigint,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.release_order_hold(subject uuid, target_order bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    authorized boolean;
    idem_key text;
    existing_id bigint;
    escrow_acc bigint;
    cust_acc bigint;
    new_entry_id bigint;
BEGIN
    SELECT o.* INTO ord FROM commerce.orders o WHERE o.id = target_order FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT (
        EXISTS (
            SELECT 1 FROM scope_probe.identity_links l
            WHERE l.person_id = ord.customer_person_id AND l.provider_subject = subject
        ) OR EXISTS (
            SELECT 1 FROM merchants.store_owners so
            JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
            JOIN scope_probe.identity_links l ON l.person_id = m.person_id
            JOIN scope_probe.grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
            WHERE so.store_id = ord.store_id AND l.provider_subject = subject
        ) OR EXISTS (
            SELECT 1 FROM scope_probe.identity_links l
            JOIN operators.operators op ON op.person_id = l.person_id
            WHERE l.provider_subject = subject AND op.state = 'active'
        )
    ) INTO authorized;
    IF NOT authorized THEN RETURN 0; END IF;

    idem_key := 'order_release:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN RETURN existing_id; END IF;

    IF ord.status NOT IN ('cancelled', 'rejected') OR
       NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text) OR
       EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || target_order::text) THEN
        RETURN -1;
    END IF;

    escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
    cust_acc := finance.ensure_account('customer', ord.customer_person_id, 'available', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (escrow_acc, cust_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'order_release', target_order, ord.currency, ord.total_minor);
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, escrow_acc, -ord.total_minor),
        (new_entry_id, cust_acc, ord.total_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = escrow_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + ord.total_minor WHERE id = cust_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_order_hold(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.release_order_hold(uuid,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.settle_completed_order(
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
        SELECT 1 FROM scope_probe.identity_links l
        JOIN operators.operators op ON op.person_id = l.person_id
        WHERE l.provider_subject = subject AND op.state = 'active'
    ) INTO is_op;

    IF NOT is_op AND NOT EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN scope_probe.identity_links l ON l.person_id = m.person_id
        JOIN scope_probe.grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
    ) THEN
        RETURN 0;
    END IF;

    idem_key := 'order_settle:' || target_order::text;
    SELECT id INTO existing_id FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN RETURN existing_id; END IF;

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
REVOKE ALL ON FUNCTION finance.settle_completed_order(uuid,bigint,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.settle_completed_order(uuid,bigint,bigint,integer) TO scope_runtime;
