-- +goose Up
-- Track explicit cash-on-delivery (COD) collection and handover settlement in
-- the double-entry finance ledger without ever inferring cash collection from
-- delivery completion.

-- +goose StatementBegin
DO $$
DECLARE
    cname text;
BEGIN
    FOR cname IN
        SELECT con.conname
        FROM pg_catalog.pg_constraint con
        JOIN pg_catalog.pg_class rel ON rel.oid = con.conrelid
        JOIN pg_catalog.pg_namespace nsp ON nsp.oid = rel.relnamespace
        WHERE nsp.nspname = 'finance'
          AND rel.relname = 'journal_entries'
          AND con.contype = 'c'
          AND pg_catalog.pg_get_constraintdef(con.oid) LIKE '%reference_type%'
    LOOP
        EXECUTE format('ALTER TABLE finance.journal_entries DROP CONSTRAINT %I', cname);
    END LOOP;
END;
$$;
-- +goose StatementEnd

ALTER TABLE finance.journal_entries
    ADD CONSTRAINT journal_entries_reference_type_check
    CHECK (reference_type IN ('topup', 'order_hold', 'order_release', 'order_settle', 'cod_collect', 'cod_handover'));

CREATE TABLE finance.cod_custody (
    order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 1 AND 9007199254740991),
    status text NOT NULL CHECK (status IN ('collected', 'handed_over')),
    collect_request_id uuid NOT NULL UNIQUE,
    collect_entry_id bigint NOT NULL REFERENCES finance.journal_entries(id),
    collected_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    handover_request_id uuid UNIQUE,
    handover_entry_id bigint REFERENCES finance.journal_entries(id),
    handed_over_by bigint REFERENCES identity.people(id),
    handed_over_at timestamptz,
    CHECK (
        (status = 'handed_over') = (
            handover_request_id IS NOT NULL AND
            handover_entry_id IS NOT NULL AND
            handed_over_by IS NOT NULL AND
            handed_over_at IS NOT NULL
        )
    )
);

CREATE INDEX cod_custody_captain_idx ON finance.cod_custody(captain_person_id, collected_at DESC);
CREATE INDEX cod_custody_status_idx ON finance.cod_custody(status, collected_at DESC);

REVOKE ALL ON TABLE finance.cod_custody FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.cod_custody_json(rec finance.cod_custody)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'orderId', rec.order_id,
        'captainPersonId', rec.captain_person_id,
        'storeId', rec.store_id,
        'currency', rec.currency,
        'amountMinor', rec.amount_minor,
        'status', rec.status,
        'collectEntryId', rec.collect_entry_id,
        'collectedAt', rec.collected_at,
        'handoverEntryId', rec.handover_entry_id,
        'handedOverAt', rec.handed_over_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cod_custody_json(finance.cod_custody) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.record_cod_collection(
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
REVOKE ALL ON FUNCTION finance.record_cod_collection(uuid, bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.record_cod_collection(uuid, bigint, uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_cod_custody(subject uuid)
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
REVOKE ALL ON FUNCTION finance.list_captain_cod_custody(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_captain_cod_custody(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_cod_custody(operator_subject uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    records_json jsonb;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF l, o;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(
        finance.cod_custody_json(r)
        ORDER BY CASE WHEN r.status = 'collected' THEN 0 ELSE 1 END, r.collected_at DESC, r.order_id DESC
    ), '[]'::jsonb)
    INTO records_json
    FROM (
        SELECT * FROM finance.cod_custody
        ORDER BY CASE WHEN status = 'collected' THEN 0 ELSE 1 END, collected_at DESC, order_id DESC
        LIMIT 200
    ) r;

    RETURN records_json;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_cod_custody(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_operator_cod_custody(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.settle_cod_handover(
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
REVOKE ALL ON FUNCTION finance.settle_cod_handover(uuid, bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.settle_cod_handover(uuid, bigint, uuid) TO scope_runtime;

-- +goose Down
DROP FUNCTION IF EXISTS finance.settle_cod_handover(uuid, bigint, uuid);
DROP FUNCTION IF EXISTS finance.list_operator_cod_custody(uuid);
DROP FUNCTION IF EXISTS finance.list_captain_cod_custody(uuid);
DROP FUNCTION IF EXISTS finance.record_cod_collection(uuid, bigint, uuid);
DROP FUNCTION IF EXISTS finance.cod_custody_json(finance.cod_custody);
DROP TABLE IF EXISTS finance.cod_custody;
ALTER TABLE finance.journal_entries DROP CONSTRAINT IF EXISTS journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries
    ADD CONSTRAINT journal_entries_reference_type_check
    CHECK (reference_type IN ('topup', 'order_hold', 'order_release', 'order_settle'));
