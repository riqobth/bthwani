-- +goose Up
-- Preserve original postings. Allocate only against verified funds and captured terms.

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
    cash_handed_over boolean;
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

    -- A recorded handover is a distinct source of funds. Never infer it from
    -- delivery completion or substitute a wallet hold for cash evidence.
    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.journal_entries collected ON collected.id=c.collect_entry_id
          AND collected.reference_type='cod_collect' AND collected.reference_id=target_order
          AND collected.currency=ord.currency AND collected.amount_minor=ord.total_minor
        JOIN finance.journal_entries handed ON handed.id=c.handover_entry_id
          AND handed.reference_type='cod_handover' AND handed.reference_id=target_order
          AND handed.currency=ord.currency AND handed.amount_minor=ord.total_minor
        WHERE c.order_id=target_order AND c.store_id=target_store
          AND c.status='handed_over' AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
    ) INTO cash_handed_over;

    IF (NOT cash_handed_over AND EXISTS (
           SELECT FROM finance.cod_custody WHERE order_id=target_order)) OR
       NOT EXISTS (SELECT FROM finance.order_commission_terms t
                   WHERE t.order_id = target_order AND t.commission_bps = settle_completed_order.commission_bps) OR
       ord.status <> 'completed' OR
       (NOT cash_handed_over AND NOT EXISTS (
           SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)) OR
       (cash_handed_over AND EXISTS (
           SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)) OR
       EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || target_order::text) THEN
        RETURN -1;
    END IF;

    fee := trunc((ord.total_minor::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := ord.total_minor - fee;

    IF cash_handed_over THEN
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
CREATE OR REPLACE FUNCTION finance.record_cod_collection(
    subject uuid,
    target_order bigint,
    request_key uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    existing_rec finance.cod_custody%ROWTYPE;
    ord commerce.orders%ROWTYPE;
    del fulfillment.deliveries%ROWTYPE;
    clearing_acc bigint;
    escrow_acc bigint;
    new_entry_id bigint;
    rec finance.cod_custody%ROWTYPE;
BEGIN
    IF subject IS NULL OR target_order IS NULL OR target_order < 1 OR request_key IS NULL THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT c.person_id INTO actor
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject AND c.active = true
    FOR SHARE OF l, c;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT * INTO existing_rec
    FROM finance.cod_custody
    WHERE collect_request_id = request_key;
    IF FOUND THEN
        IF existing_rec.order_id = target_order AND existing_rec.captain_person_id = actor THEN
            RETURN finance.cod_custody_json(existing_rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO ord
    FROM commerce.orders
    WHERE id = target_order
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT * INTO del
    FROM fulfillment.deliveries
    WHERE order_id = target_order
    FOR UPDATE;
    IF NOT FOUND OR del.captain_id IS DISTINCT FROM actor THEN
        RETURN '404'::jsonb;
    END IF;

    -- Platform Captains retain cash. The legacy escrow/handover flow cannot
    -- represent their coverage and replenishment. Preserve existing receipts
    -- above for reconciliation, but do not create new legacy postings.
    IF ord.delivery_source = 'bthwani' THEN RETURN '409'::jsonb; END IF;
    IF del.stage <> 'delivered' OR ord.total_minor < 1 THEN
        RETURN '409'::jsonb;
    END IF;

    IF EXISTS (SELECT 1 FROM finance.cod_custody WHERE order_id = target_order) THEN
        RETURN '409'::jsonb;
    END IF;

    -- Do not allow COD cash collection on wallet-paid orders that already hold escrow.
    IF EXISTS (
        SELECT 1 FROM finance.journal_entries
        WHERE reference_type = 'order_hold' AND reference_id = target_order
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    clearing_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    escrow_acc := finance.ensure_account('captain', actor, 'escrow', ord.currency);

    PERFORM id FROM finance.accounts WHERE id IN (clearing_acc, escrow_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(
        'cod_collect:' || request_key::text,
        'cod_collect',
        target_order,
        ord.currency,
        ord.total_minor
    );
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, clearing_acc, -ord.total_minor),
        (new_entry_id, escrow_acc, ord.total_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - ord.total_minor WHERE id = clearing_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + ord.total_minor WHERE id = escrow_acc;

    INSERT INTO finance.cod_custody (
        order_id, captain_person_id, store_id, currency, amount_minor,
        status, collect_request_id, collect_entry_id
    ) VALUES (
        target_order, actor, ord.store_id, ord.currency, ord.total_minor,
        'collected', request_key, new_entry_id
    )
    RETURNING * INTO rec;

    RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN
    RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.settle_cod_handover(
    operator_subject uuid,
    target_order bigint,
    request_key uuid
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_person bigint;
    existing_rec finance.cod_custody%ROWTYPE;
    rec finance.cod_custody%ROWTYPE;
    escrow_acc bigint;
    clearing_acc bigint;
    new_entry_id bigint;
BEGIN
    IF operator_subject IS NULL OR target_order IS NULL OR target_order < 1 OR request_key IS NULL THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT o.person_id INTO op_person
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF l, o;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT * INTO existing_rec
    FROM finance.cod_custody
    WHERE handover_request_id = request_key;
    IF FOUND THEN
        IF existing_rec.order_id = target_order THEN
            RETURN finance.cod_custody_json(existing_rec);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO rec
    FROM finance.cod_custody
    WHERE order_id = target_order
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    -- A platform Captain does not physically hand cash to BTHWANI.
    -- Existing receipts above remain readable for reconciliation.
    IF EXISTS (SELECT FROM commerce.orders WHERE id=target_order AND delivery_source='bthwani') THEN
        RETURN '409'::jsonb;
    END IF;
    IF rec.status <> 'collected' THEN
        RETURN '409'::jsonb;
    END IF;

    escrow_acc := finance.ensure_account('captain', rec.captain_person_id, 'escrow', rec.currency);
    clearing_acc := finance.ensure_account('platform', 0, 'clearing', rec.currency);

    PERFORM id FROM finance.accounts WHERE id IN (escrow_acc, clearing_acc) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(
        'cod_handover:' || request_key::text,
        'cod_handover',
        target_order,
        rec.currency,
        rec.amount_minor
    );
    INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
        (new_entry_id, escrow_acc, -rec.amount_minor),
        (new_entry_id, clearing_acc, rec.amount_minor);

    UPDATE finance.accounts SET balance_minor = balance_minor - rec.amount_minor WHERE id = escrow_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + rec.amount_minor WHERE id = clearing_acc;

    UPDATE finance.cod_custody
    SET status = 'handed_over',
        handover_request_id = request_key,
        handover_entry_id = new_entry_id,
        handed_over_by = op_person,
        handed_over_at = clock_timestamp()
    WHERE order_id = target_order
    RETURNING * INTO rec;

    RETURN finance.cod_custody_json(rec);
EXCEPTION WHEN unique_violation THEN
    RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_captain_cod_custody(subject uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    balances_json jsonb;
    pending_json jsonb;
    records_json jsonb;
BEGIN
    SELECT c.person_id INTO actor
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject AND c.active = true
    FOR SHARE OF l, c;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'currency', a.currency,
            'balanceMinor', a.balance_minor
        ) ORDER BY a.currency
    ), '[]'::jsonb)
    INTO balances_json
    FROM finance.accounts a
    WHERE a.owner_type = 'captain'
      AND a.owner_id = actor
      AND a.account_kind = 'escrow'
      AND a.balance_minor > 0;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'orderId', p.id,
            'storeId', p.store_id,
            'currency', p.currency,
            'totalMinor', p.total_minor
        ) ORDER BY p.id DESC
    ), '[]'::jsonb)
    INTO pending_json
    FROM (
        SELECT o.id, o.store_id, o.currency, o.total_minor
        FROM fulfillment.deliveries d
        JOIN commerce.orders o ON o.id = d.order_id
        WHERE d.captain_id = actor
          AND d.stage = 'delivered'
          AND o.delivery_source IS DISTINCT FROM 'bthwani'
          AND o.total_minor > 0
          AND NOT EXISTS (
              SELECT 1 FROM finance.journal_entries je
              WHERE je.reference_type = 'order_hold' AND je.reference_id = o.id
          )
          AND NOT EXISTS (
              SELECT 1 FROM finance.cod_custody cc
              WHERE cc.order_id = o.id
          )
        ORDER BY o.id DESC
        LIMIT 100
    ) p;

    SELECT coalesce(jsonb_agg(
        finance.cod_custody_json(r) ORDER BY r.collected_at DESC, r.order_id DESC
    ), '[]'::jsonb)
    INTO records_json
    FROM (
        SELECT * FROM finance.cod_custody
        WHERE captain_person_id = actor
        ORDER BY collected_at DESC, order_id DESC
        LIMIT 100
    ) r;

    RETURN jsonb_build_object(
        'balances', balances_json,
        'pendingOrders', pending_json,
        'records', records_json
    );
END;
$$;
-- +goose StatementEnd

CREATE OR REPLACE VIEW finance.operator_unsettled_orders AS
SELECT o.id AS order_id, o.store_id, o.currency, o.total_minor, t.commission_bps
FROM commerce.orders o
LEFT JOIN finance.order_commission_terms t ON t.order_id=o.id
WHERE o.status='completed'
  AND (EXISTS (SELECT FROM finance.journal_entries e WHERE e.idempotency_key='order_hold:' || o.id::text)
       OR EXISTS (SELECT FROM finance.cod_custody c WHERE c.order_id=o.id AND c.status='handed_over'))
  AND NOT EXISTS (SELECT FROM finance.journal_entries e
      WHERE e.idempotency_key IN ('order_release:' || o.id::text,'order_settle:' || o.id::text));

-- +goose Down
-- Forward recovery preserves financial history.
