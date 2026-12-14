-- +goose Up
-- Transfer existing tables without copying rows or changing their identity,
-- constraints, triggers, privileges or authoritative writer.
ALTER TABLE scope_probe.people SET SCHEMA identity;
ALTER TABLE scope_probe.identity_links SET SCHEMA identity;
ALTER TABLE scope_probe.stores SET SCHEMA merchants;
ALTER TABLE scope_probe.grants SET SCHEMA identity;
ALTER TABLE identity.grants RENAME TO store_access_grants;

-- Stored function bodies use textual relation names; preserve the exact
-- business definitions and privileges with explicit replacements.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.create_item(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_title text,
    item_unit text,
    item_price bigint,
    item_currency text,
    item_stock integer,
    item_available boolean
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    merchant bigint;
    result bigint;
BEGIN
    SELECT m.id INTO merchant
    FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND o.store_id = target_store
    FOR UPDATE OF m FOR SHARE OF o, l, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT i.id INTO result
    FROM catalog.store_items i
    WHERE i.request_id = request_key
      AND i.store_id = target_store
      AND (i.title, i.unit, i.price_minor, i.currency, i.stock_qty, i.available)
          = (item_title, item_unit, item_price, item_currency, item_stock, item_available);
    IF FOUND THEN RETURN result; END IF;

    IF EXISTS (SELECT 1 FROM catalog.store_items WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    LOOP
        INSERT INTO catalog.store_items (id, store_id, request_id, title, unit, price_minor, currency, stock_qty, available)
        VALUES (nextval('catalog.item_ids'), target_store, request_key, item_title, item_unit, item_price, item_currency, item_stock, item_available)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    RETURN result;
EXCEPTION WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.update_item(
    subject uuid,
    target_store bigint,
    target_item bigint,
    expected bigint,
    item_title text,
    item_unit text,
    item_price bigint,
    item_currency text,
    item_stock integer,
    item_available boolean
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_item catalog.store_items%ROWTYPE;
BEGIN
    SELECT i.* INTO current_item
    FROM catalog.store_items i
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND i.store_id = target_store AND i.id = target_item
    FOR UPDATE OF i;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_item.revision <> expected THEN
        IF current_item.revision - 1 = expected AND
           (current_item.title, current_item.unit, current_item.price_minor, current_item.currency, current_item.stock_qty, current_item.available)
            = (item_title, item_unit, item_price, item_currency, item_stock, item_available)
        THEN
            RETURN current_item.revision;
        END IF;
        RETURN -1;
    END IF;

    UPDATE catalog.store_items
    SET title = item_title,
        unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        stock_qty = item_stock,
        available = item_available,
        revision = revision + 1
    WHERE id = target_item;
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    required_status text;
    next_status text;
    current_order commerce.orders%ROWTYPE;
BEGIN
    CASE action
        WHEN 'accept' THEN
            required_status := 'pending';
            next_status := 'accepted';
        WHEN 'reject' THEN
            required_status := 'pending';
            next_status := 'rejected';
        WHEN 'mark_ready' THEN
            required_status := 'accepted';
            next_status := 'ready';
        WHEN 'complete' THEN
            required_status := 'ready';
            next_status := 'completed';
        ELSE
            RETURN -1;
    END CASE;

    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id AND l.provider_subject = subject
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE o.store_id = target_store AND o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = next_status THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> required_status THEN
        RETURN -1;
    END IF;

    IF action = 'reject' THEN
        PERFORM i.id
        FROM catalog.store_items i
        JOIN commerce.order_items oi ON oi.item_id = i.id
        WHERE oi.order_id = target_order
        ORDER BY i.id
        FOR UPDATE OF i;

        UPDATE catalog.store_items i
        SET stock_qty = i.stock_qty + oi.quantity
        FROM commerce.order_items oi
        WHERE oi.order_id = target_order AND i.id = oi.item_id;
    END IF;

    UPDATE commerce.orders
    SET status = next_status, revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.cancel_and_restock(subject uuid, target_order bigint, expected bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_order commerce.orders%ROWTYPE;
BEGIN
    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = 'cancelled' THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> 'pending' THEN
        RETURN -1;
    END IF;

    PERFORM i.id
    FROM catalog.store_items i
    JOIN commerce.order_items oi ON oi.item_id = i.id
    WHERE oi.order_id = target_order
    ORDER BY i.id
    FOR UPDATE OF i;

    UPDATE catalog.store_items i
    SET stock_qty = i.stock_qty + oi.quantity
    FROM commerce.order_items oi
    WHERE oi.order_id = target_order AND i.id = oi.item_id;

    UPDATE commerce.orders
    SET status = 'cancelled', revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_ids bigint[],
    quantities integer[]
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person bigint;
    existing_order RECORD;
    matched_count integer;
    currency_count integer;
    order_currency text;
    computed_total numeric;
    final_total bigint;
    result bigint;
BEGIN
    IF item_ids IS NULL OR quantities IS NULL OR
       cardinality(item_ids) < 1 OR cardinality(item_ids) > 50 OR
       cardinality(item_ids) <> cardinality(quantities) THEN
        RETURN -2;
    END IF;

    IF EXISTS (
        SELECT 1 FROM unnest(item_ids, quantities) AS r(item_id, qty)
        WHERE r.item_id IS NULL OR r.item_id < 1 OR r.item_id > 9007199254740991 OR
              r.qty IS NULL OR r.qty < 1 OR r.qty > 10000
    ) THEN
        RETURN -2;
    END IF;

    IF (SELECT count(DISTINCT x) FROM unnest(item_ids) AS x) <> cardinality(item_ids) THEN
        RETURN -2;
    END IF;

    SELECT l.person_id INTO person
    FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    SELECT o.id, o.customer_person_id, o.store_id INTO existing_order
    FROM commerce.orders o
    WHERE o.request_id = request_key
    FOR SHARE;
    IF FOUND THEN
        IF existing_order.customer_person_id = person AND existing_order.store_id = target_store AND
           NOT EXISTS (
               SELECT 1 FROM (
                   SELECT item_id, quantity FROM commerce.order_items WHERE order_id = existing_order.id
               ) AS a
               FULL OUTER JOIN (
                   SELECT r.item_id, r.qty AS quantity FROM unnest(item_ids, quantities) AS r(item_id, qty)
               ) AS b
               ON a.item_id = b.item_id AND a.quantity = b.quantity
               WHERE a.item_id IS NULL OR b.item_id IS NULL
           )
        THEN
            RETURN existing_order.id;
        END IF;
        RETURN -1;
    END IF;

    PERFORM 1
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target_store AND d.stage = 'published'
    FOR SHARE OF d, m;
    IF NOT FOUND THEN RETURN 0; END IF;

    PERFORM i.id
    FROM catalog.store_items i
    JOIN unnest(item_ids) AS r(item_id) ON r.item_id = i.id
    WHERE i.store_id = target_store
    ORDER BY i.id
    FOR UPDATE OF i;

    SELECT count(*)::integer,
           count(DISTINCT i.currency)::integer,
           MIN(i.currency),
           COALESCE(SUM(i.price_minor::numeric * r.qty::numeric), 0)
    INTO matched_count, currency_count, order_currency, computed_total
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    WHERE i.available = true AND i.stock_qty >= r.qty;

    IF matched_count <> cardinality(item_ids) OR currency_count <> 1 OR
       computed_total < 1 OR computed_total > 9007199254740991 THEN
        RETURN -3;
    END IF;
    final_total := computed_total::bigint;

    UPDATE catalog.store_items i
    SET stock_qty = i.stock_qty - r.qty
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    WHERE i.id = r.item_id AND i.store_id = target_store;

    LOOP
        INSERT INTO commerce.orders (id, request_id, customer_person_id, store_id, status, currency, total_minor)
        VALUES (nextval('commerce.order_ids'), request_key, person, target_store, 'pending', order_currency, final_total)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;

    INSERT INTO commerce.order_items (order_id, item_id, title, unit, unit_price_minor, quantity, line_total_minor)
    SELECT result, i.id, i.title, i.unit, i.price_minor, r.qty, (i.price_minor::numeric * r.qty::numeric)::bigint
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    ORDER BY i.id;

    RETURN result;
EXCEPTION WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.credit_customer_wallet(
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
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF credit_amount IS NULL OR credit_amount < 1 OR credit_amount > 9007199254740991 OR
       curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM identity.people WHERE id = target_person FOR UPDATE;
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.release_order_hold(subject uuid, target_order bigint)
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
            SELECT 1 FROM identity.identity_links l
            WHERE l.person_id = ord.customer_person_id AND l.provider_subject = subject
        ) OR EXISTS (
            SELECT 1 FROM merchants.store_owners so
            JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
            JOIN identity.identity_links l ON l.person_id = m.person_id
            JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
            WHERE so.store_id = ord.store_id AND l.provider_subject = subject
        ) OR EXISTS (
            SELECT 1 FROM identity.identity_links l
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.set_store_commission(operator_subject uuid, target_store bigint, bps integer)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF bps IS NULL OR bps < 0 OR bps > 5000 THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM merchants.stores WHERE id = target_store FOR KEY SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    INSERT INTO finance.store_commissions (store_id, commission_bps, updated_at)
    VALUES (target_store, bps, now())
    ON CONFLICT (store_id) DO UPDATE
        SET commission_bps = EXCLUDED.commission_bps,
            updated_at = EXCLUDED.updated_at;
    RETURN target_store;
END;
$$;
-- +goose StatementEnd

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
    WHERE ord.id = target_order;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT COALESCE(sc.commission_bps, 500)::integer INTO bps
    FROM merchants.stores s
    LEFT JOIN finance.store_commissions sc ON sc.store_id = s.id
    WHERE s.id = target_store;

    RETURN finance.settle_completed_order(operator_subject, target_store, target_order, bps);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    task fulfillment.deliveries%ROWTYPE;
BEGIN
    IF action = 'receive' THEN
        PERFORM 1 FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
        WHERE o.id=target_order AND l.provider_subject=subject FOR UPDATE OF o FOR SHARE OF l;
        IF NOT FOUND THEN RETURN 0; END IF;
        SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target_order;
        -- A retry after commit is handled by the existing actor/revision event.
        IF task.stage = 'picked_up' THEN
            IF task.retry_after > clock_timestamp() THEN RETURN -1; END IF;
            IF task.handoff_code IS DISTINCT FROM proof THEN
                UPDATE fulfillment.deliveries SET retry_after=clock_timestamp()+interval '3 seconds'
                WHERE order_id=target_order;
                RETURN -1;
            END IF;
        END IF;
    END IF;
    RETURN fulfillment.transition(subject,target_order,expected,action,NULL);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    captain fulfillment.captains%ROWTYPE;
BEGIN
    IF expected IS NULL OR expected < 1 OR duration_minutes IS NULL OR duration_minutes NOT BETWEEN 0 AND 1440 THEN
        RETURN -1;
    END IF;
    SELECT c.* INTO captain FROM fulfillment.captains c
    JOIN identity.identity_links l ON l.person_id = c.person_id
    WHERE c.active AND l.provider_subject = subject FOR UPDATE OF c FOR SHARE OF l;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- A lost response cannot extend a window or undo a later stop.
    IF captain.availability_revision <> expected THEN
        IF captain.availability_revision - 1 = expected AND captain.last_minutes = duration_minutes THEN
            RETURN captain.availability_revision;
        END IF;
        RETURN -1;
    END IF;

    UPDATE fulfillment.captains
    SET availability_revision = expected + 1, last_minutes = duration_minutes,
        available_until = CASE WHEN duration_minutes > 0 THEN clock_timestamp() + make_interval(mins => duration_minutes) END
    WHERE person_id = captain.person_id;
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.set_store_captain(subject uuid, target_store bigint, target_captain bigint, is_active boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    owner_person bigint;
    cap_active boolean;
BEGIN
    IF is_active IS NULL THEN
        RETURN -3;
    END IF;

    SELECT m.person_id INTO owner_person
    FROM identity.identity_links l
    JOIN merchants.merchants m ON m.person_id = l.person_id AND m.state = 'active'
    JOIN merchants.store_owners so ON so.merchant_id = m.id AND so.store_id = target_store
    JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject
    FOR SHARE OF l, m, so, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF target_captain = owner_person THEN
        RETURN -1;
    END IF;

    SELECT c.active INTO cap_active
    FROM fulfillment.captains c
    WHERE c.person_id = target_captain
    FOR KEY SHARE;
    IF NOT FOUND THEN RETURN -4; END IF;

    IF is_active AND NOT cap_active THEN
        RETURN -1;
    END IF;

    INSERT INTO fulfillment.memberships (person_id, store_id, active)
    VALUES (target_captain, target_store, is_active)
    ON CONFLICT (person_id, store_id) DO UPDATE
        SET active = EXCLUDED.active;
    RETURN target_captain;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint,
                                       action text, target_store bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    actor bigint;
    owner_person bigint;
    next_revision bigint;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR action IS NULL THEN RETURN -1; END IF;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so,m;
    IF NOT FOUND AND action NOT IN ('receive','pickup') THEN RETURN 0; END IF;

    IF action IN ('authorize','reoffer') THEN
        IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN RETURN 0; END IF;
        PERFORM 1 FROM identity.store_access_grants WHERE store_id = target_store
            AND person_id = actor AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSIF action IN ('request','withdraw','receive') THEN
        IF actor <> ord.customer_person_id OR target_store IS NOT NULL THEN RETURN 0; END IF;
    ELSIF action IN ('claim','pickup') THEN
        IF target_store IS NOT NULL OR actor = ord.customer_person_id OR actor = owner_person OR
           (task.captain_id IS DISTINCT FROM actor AND
             (action <> 'claim' OR task.stage IS DISTINCT FROM 'offered')) THEN RETURN 0; END IF;
        PERFORM 1 FROM fulfillment.captains c JOIN fulfillment.memberships ms ON ms.person_id = c.person_id
        WHERE c.person_id = actor AND c.active AND ms.store_id = ord.store_id AND ms.active
          AND (task.captain_id = actor OR c.available_until > clock_timestamp())
        FOR SHARE OF c,ms;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSE
        RETURN -1;
    END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
            AND e.actor_id = actor AND e.action = $4
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;
    IF ord.status <> 'ready' THEN RETURN -1; END IF;

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn' OR
       (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           OR NOT EXISTS (SELECT FROM fulfillment.memberships ms JOIN fulfillment.captains c USING (person_id)
               WHERE ms.store_id = ord.store_id AND ms.active AND c.active
               AND c.person_id NOT IN (actor,owner_person) AND c.available_until > clock_timestamp())
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
        VALUES (target_order,'offered',clock_timestamp() + offer_window)
        ON CONFLICT (order_id) DO UPDATE SET stage = 'offered', offer_expires_at = excluded.offer_expires_at;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'withdrawn', offer_expires_at = NULL WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries SET stage = 'assigned', captain_id = actor, offer_expires_at = NULL
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN RETURN -1; END IF;
    ELSIF action = 'reoffer' AND task.stage = 'assigned' THEN
        UPDATE fulfillment.deliveries SET stage = 'offered', captain_id = NULL,
            offer_expires_at = clock_timestamp() + offer_window WHERE order_id = target_order;
    ELSIF action = 'authorize' AND task.stage = 'assigned' THEN
        PERFORM 1 FROM fulfillment.captains c JOIN fulfillment.memberships ms USING (person_id)
        WHERE c.person_id = task.captain_id AND c.active AND ms.store_id = ord.store_id AND ms.active
        FOR SHARE OF c,ms;
        IF NOT FOUND THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'authorized' WHERE order_id = target_order;
    ELSIF action = 'pickup' AND task.stage = 'authorized' THEN
        UPDATE fulfillment.deliveries SET stage = 'picked_up' WHERE order_id = target_order;
    ELSIF action = 'receive' AND task.stage = 'picked_up' THEN
        UPDATE fulfillment.deliveries SET stage = 'delivered' WHERE order_id = target_order;
    ELSE
        RETURN -1;
    END IF;
    next_revision := commerce.advance_delivery(target_order, action = 'receive');
    INSERT INTO fulfillment.events(order_id,revision,actor_id,action)
    VALUES (target_order,next_revision,actor,action);
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.apply_captain(subject uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor_person bigint;
BEGIN
    SELECT person_id INTO actor_person
    FROM identity.identity_links
    WHERE provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    INSERT INTO fulfillment.captains (person_id, active, available_until, application_pending)
    VALUES (actor_person, false, NULL, true)
    ON CONFLICT (person_id) DO NOTHING;

    RETURN actor_person;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.apply_merchant(subject uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor_person bigint;
    result_id bigint;
BEGIN
    SELECT person_id INTO actor_person
    FROM identity.identity_links
    WHERE provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT m.id INTO result_id FROM merchants.merchants m WHERE m.person_id = actor_person;
    IF FOUND THEN RETURN result_id; END IF;

    INSERT INTO merchants.merchants (id, person_id, state)
    VALUES (nextval('merchants.merchant_id_seq'::regclass), actor_person, 'pending')
    ON CONFLICT (person_id) DO NOTHING;

    SELECT m.id INTO result_id FROM merchants.merchants m WHERE m.person_id = actor_person;
    RETURN result_id;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.register_person(subject uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing_person bigint;
    new_id bigint;
BEGIN
    IF subject IS NULL THEN RETURN 0; END IF;
    SELECT person_id INTO existing_person FROM identity.identity_links WHERE provider_subject = subject;
    IF FOUND THEN RETURN existing_person; END IF;
    IF EXISTS (SELECT FROM identity.retired_subjects WHERE provider_subject = subject) THEN
        RETURN 0;
    END IF;

    new_id := nextval('identity.person_id_seq'::regclass);
    INSERT INTO identity.people (id) VALUES (new_id);
    INSERT INTO identity.identity_links (provider_subject, person_id)
    VALUES (subject, new_id)
    ON CONFLICT (provider_subject) DO NOTHING;

    SELECT person_id INTO existing_person FROM identity.identity_links WHERE provider_subject = subject;
    IF existing_person IS DISTINCT FROM new_id THEN
        DELETE FROM identity.people WHERE id = new_id;
    END IF;
    RETURN COALESCE(existing_person, 0);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.create_draft(subject uuid, request_key uuid, display_name text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    merchant bigint;
    person bigint;
    result bigint;
BEGIN
    SELECT m.id, m.person_id INTO merchant, person
    FROM identity.identity_links AS l
    JOIN merchants.merchants AS m ON m.person_id = l.person_id
    WHERE l.provider_subject = subject AND m.state = 'active'
    FOR UPDATE OF m FOR SHARE OF l;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT d.store_id INTO result FROM merchants.store_drafts AS d
    JOIN merchants.store_owners AS o ON o.store_id = d.store_id
    JOIN identity.store_access_grants AS g ON g.store_id = d.store_id
    WHERE d.request_id = request_key AND o.merchant_id = merchant
      AND g.person_id = person AND g.revoked_at IS NULL AND d.original_name = display_name
    FOR SHARE OF o, g;
    IF FOUND THEN RETURN result; END IF;
    IF EXISTS (SELECT FROM merchants.store_drafts WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    -- Existing imported IDs can be sparse, including the maximum safe ID.
    LOOP
        INSERT INTO merchants.stores (id, name)
        VALUES (nextval('merchants.store_ids'), display_name)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    INSERT INTO merchants.store_owners VALUES (result, merchant);
    INSERT INTO merchants.store_drafts VALUES (result, request_key, display_name);
    INSERT INTO identity.store_access_grants (store_id, person_id) VALUES (result, person);
    RETURN result;
EXCEPTION WHEN unique_violation THEN
    -- Concurrent use by a different Merchant rolls back all effects.
    RETURN -1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    current_draft merchants.store_drafts%ROWTYPE;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF decision NOT IN ('publish', 'return_to_draft') OR (decision = 'return_to_draft' AND btrim(note) = '') THEN
        RETURN -1;
    END IF;

    SELECT d.* INTO current_draft
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target
    FOR UPDATE OF d;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_draft.revision <> expected THEN
        IF current_draft.revision - 1 = expected AND
           ((decision = 'publish' AND current_draft.stage = 'published') OR
            (decision = 'return_to_draft' AND current_draft.stage = 'draft')) AND
           current_draft.review_note = note
        THEN
            RETURN current_draft.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_draft.stage <> 'submitted' THEN
        RETURN -1;
    END IF;

    IF decision = 'publish' THEN
        UPDATE merchants.store_drafts
        SET stage = 'published', published_at = now(), review_note = note, revision = revision + 1
        WHERE store_id = target;
    ELSE
        UPDATE merchants.store_drafts
        SET stage = 'draft', published_at = NULL, review_note = note, revision = revision + 1
        WHERE store_id = target;
    END IF;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.save_draft(subject uuid, target bigint, expected bigint,
 display_name text, new_city text, new_address text, new_activity text, new_stage text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
 current_profile merchants.owner_drafts%ROWTYPE;
BEGIN
 SELECT * INTO current_profile FROM merchants.owner_drafts
 WHERE provider_subject=subject AND id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF current_profile.revision <> expected THEN
   -- A lost response may be replayed only against its immediate, identical result.
   IF current_profile.revision-1=expected AND
    (current_profile.name,current_profile.city,current_profile.address,current_profile.activity,current_profile.stage)
     = (display_name,new_city,new_address,new_activity,new_stage)
   THEN RETURN current_profile.revision; END IF;
   RETURN -1;
 END IF;
 IF current_profile.stage = 'published' THEN RETURN -1; END IF;
 IF current_profile.stage='submitted' AND
    (new_stage <> 'draft' OR
     (current_profile.name,current_profile.city,current_profile.address,current_profile.activity)
      <> (display_name,new_city,new_address,new_activity))
 THEN RETURN -1; END IF;
 UPDATE merchants.stores SET name=display_name WHERE id=target;
 UPDATE merchants.store_drafts SET city=new_city,address=new_address,activity=new_activity,
     stage=new_stage,review_note='',revision=revision+1 WHERE store_id=target;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION operators.set_captain_state(operator_subject uuid, target_person bigint, is_active boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF is_active IS NULL THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM identity.people WHERE id = target_person FOR KEY SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    INSERT INTO fulfillment.captains (person_id, active, available_until)
    VALUES (target_person, is_active, NULL)
    ON CONFLICT (person_id) DO UPDATE
        SET active = EXCLUDED.active,
        application_pending = false,
            available_until = CASE WHEN EXCLUDED.active THEN fulfillment.captains.available_until ELSE NULL END;
    RETURN target_person;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION operators.set_merchant_state(operator_subject uuid, target_person bigint, new_state text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    result_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF new_state IS NULL OR new_state NOT IN ('pending', 'active', 'suspended') THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM identity.people WHERE id = target_person FOR KEY SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT m.id INTO result_id
    FROM merchants.merchants m
    WHERE m.person_id = target_person
    FOR UPDATE;
    IF FOUND THEN
        UPDATE merchants.merchants SET state = new_state WHERE id = result_id;
        RETURN result_id;
    END IF;

    INSERT INTO merchants.merchants (id, person_id, state)
    VALUES (nextval('merchants.merchant_id_seq'::regclass), target_person, new_state)
    RETURNING id INTO result_id;
    RETURN result_id;
END;
$$;
-- +goose StatementEnd

-- Empty historical namespace only; RESTRICT fails if any object remains.
DROP SCHEMA scope_probe RESTRICT;
