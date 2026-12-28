-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #293: Automated daily payment provider reconciliation run surfacing
-- discrepancies to Operator Finance WITHOUT automatic mutation of any balance or ledger entry.

CREATE TABLE finance.provider_reconciliation_runs (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_date date NOT NULL,
    provider text NOT NULL CHECK (provider IN ('all', 'synthetic-a', 'synthetic-b')),
    trigger_kind text NOT NULL CHECK (trigger_kind IN ('scheduled_daily', 'operator_manual')),
    triggered_by bigint REFERENCES identity.people(id),
    checked_payouts integer NOT NULL DEFAULT 0 CHECK (checked_payouts >= 0),
    checked_topups integer NOT NULL DEFAULT 0 CHECK (checked_topups >= 0),
    discrepancy_count integer NOT NULL DEFAULT 0 CHECK (discrepancy_count >= 0),
    status text NOT NULL CHECK (status IN ('clean', 'discrepancies_found')),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp()
);

CREATE UNIQUE INDEX provider_reconciliation_one_daily_scheduled_idx
    ON finance.provider_reconciliation_runs (run_date, provider)
    WHERE (trigger_kind = 'scheduled_daily');

CREATE TABLE finance.provider_reconciliation_discrepancies (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id bigint NOT NULL REFERENCES finance.provider_reconciliation_runs(id),
    provider text NOT NULL CHECK (provider IN ('synthetic-a', 'synthetic-b')),
    flow_kind text NOT NULL CHECK (flow_kind IN ('payout', 'topup')),
    reference_key text NOT NULL CHECK (char_length(reference_key) BETWEEN 1 AND 128),
    discrepancy_kind text NOT NULL CHECK (discrepancy_kind IN (
        'stale_pending_payout',
        'payout_ledger_mismatch',
        'stale_pending_topup',
        'topup_ledger_mismatch'
    )),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    expected_minor bigint NOT NULL CHECK (expected_minor >= 0),
    ledger_minor bigint NOT NULL CHECK (ledger_minor >= 0),
    detail text NOT NULL CHECK (char_length(detail) BETWEEN 1 AND 300),
    acknowledged_at timestamp with time zone,
    acknowledged_by bigint REFERENCES identity.people(id),
    acknowledgement_note text CHECK (
        acknowledgement_note IS NULL OR (
            char_length(acknowledgement_note) BETWEEN 3 AND 300
            AND acknowledgement_note = btrim(acknowledgement_note)
            AND acknowledgement_note !~ '[[:cntrl:]]'
        )
    ),
    CONSTRAINT provider_reconciliation_ack_consistency CHECK (
        (acknowledged_at IS NULL) = (acknowledged_by IS NULL)
        AND (acknowledged_at IS NULL) = (acknowledgement_note IS NULL)
    )
);

CREATE INDEX provider_reconciliation_discrepancies_run_idx
    ON finance.provider_reconciliation_discrepancies (run_id, id);

-- +goose StatementBegin
CREATE FUNCTION finance.provider_reconciliation_discrepancy_json(d finance.provider_reconciliation_discrepancies) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', d.id,
        'runId', d.run_id,
        'provider', d.provider,
        'flowKind', d.flow_kind,
        'referenceKey', d.reference_key,
        'discrepancyKind', d.discrepancy_kind,
        'currency', d.currency,
        'expectedMinor', d.expected_minor,
        'ledgerMinor', d.ledger_minor,
        'detail', d.detail,
        'acknowledgedAt', d.acknowledged_at,
        'acknowledgedBy', d.acknowledged_by,
        'acknowledgementNote', d.acknowledgement_note
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.provider_reconciliation_discrepancy_json(d finance.provider_reconciliation_discrepancies) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.provider_reconciliation_run_json(r finance.provider_reconciliation_runs) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'runDate', r.run_date::text,
        'provider', r.provider,
        'triggerKind', r.trigger_kind,
        'triggeredBy', r.triggered_by,
        'checkedPayouts', r.checked_payouts,
        'checkedTopups', r.checked_topups,
        'discrepancyCount', r.discrepancy_count,
        'status', r.status,
        'createdAt', r.created_at,
        'discrepancies', coalesce((
            SELECT jsonb_agg(finance.provider_reconciliation_discrepancy_json(d) ORDER BY d.id ASC)
            FROM finance.provider_reconciliation_discrepancies d
            WHERE d.run_id = r.id
        ), '[]'::jsonb)
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.provider_reconciliation_run_json(r finance.provider_reconciliation_runs) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.run_provider_reconciliation(subject uuid, p_run_date date, p_provider text, p_trigger_kind text DEFAULT 'operator_manual') RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint := NULL;
    existing finance.provider_reconciliation_runs%ROWTYPE;
    run_row finance.provider_reconciliation_runs%ROWTYPE;
    payout_count integer := 0;
    topup_count integer := 0;
    disc_count integer := 0;
BEGIN
    IF p_run_date IS NULL
       OR p_provider IS NULL OR p_provider NOT IN ('all', 'synthetic-a', 'synthetic-b')
       OR p_trigger_kind IS NULL OR p_trigger_kind NOT IN ('scheduled_daily', 'operator_manual') THEN
        RETURN '400'::jsonb;
    END IF;

    IF p_trigger_kind = 'operator_manual' OR subject IS NOT NULL THEN
        SELECT o.person_id INTO actor
        FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        WHERE l.provider_subject = subject
        FOR SHARE OF l, o;
        IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
    END IF;

    IF p_trigger_kind = 'scheduled_daily' THEN
        PERFORM pg_advisory_xact_lock(hashtextextended('finance.provider_reconciliation:' || p_run_date::text || ':' || p_provider, 0));
        SELECT * INTO existing
        FROM finance.provider_reconciliation_runs
        WHERE run_date = p_run_date
          AND provider = p_provider
          AND trigger_kind = 'scheduled_daily';
        IF FOUND THEN
            RETURN finance.provider_reconciliation_run_json(existing);
        END IF;
    END IF;

    -- Strictly read-only inspection against provider records and ledger entries.
    SELECT count(*)::integer INTO payout_count
    FROM finance.synthetic_payouts p
    WHERE p_provider = 'all' OR p.provider = p_provider;

    SELECT count(*)::integer INTO topup_count
    FROM finance.synthetic_topups t
    WHERE p_provider = 'all' OR t.provider = p_provider;

    INSERT INTO finance.provider_reconciliation_runs(
        run_date, provider, trigger_kind, triggered_by,
        checked_payouts, checked_topups, discrepancy_count, status
    ) VALUES (
        p_run_date, p_provider, p_trigger_kind, actor,
        payout_count, topup_count, 0, 'clean'
    ) RETURNING * INTO run_row;

    -- 1. Stale pending payouts (not canceled, not rejected, no final result, older than run_date window)
    INSERT INTO finance.provider_reconciliation_discrepancies(
        run_id, provider, flow_kind, reference_key, discrepancy_kind,
        currency, expected_minor, ledger_minor, detail
    )
    SELECT
        run_row.id,
        p.provider,
        'payout',
        p.request_id::text,
        'stale_pending_payout',
        p.currency,
        p.amount,
        0,
        'Payout remains pending without final provider confirmation'
    FROM finance.synthetic_payouts p
    LEFT JOIN finance.synthetic_payout_results pr ON pr.request_id = p.request_id
    WHERE (p_provider = 'all' OR p.provider = p_provider)
      AND NOT EXISTS (SELECT 1 FROM finance.synthetic_payout_cancellations c WHERE c.request_id = p.request_id)
      AND NOT EXISTS (SELECT 1 FROM finance.synthetic_payout_reviews rv WHERE rv.request_id = p.request_id AND rv.decision = 'rejected')
      AND (pr.request_id IS NULL OR pr.status = 'pending')
      AND p.created_at <= ((p_run_date::timestamp + interval '1 day') AT TIME ZONE 'Asia/Aden') - interval '24 hours';

    -- 2. Payout ledger mismatches (hold or settlement journal entry missing or amount/currency differs)
    INSERT INTO finance.provider_reconciliation_discrepancies(
        run_id, provider, flow_kind, reference_key, discrepancy_kind,
        currency, expected_minor, ledger_minor, detail
    )
    SELECT
        run_row.id,
        p.provider,
        'payout',
        p.request_id::text,
        'payout_ledger_mismatch',
        p.currency,
        p.amount,
        coalesce(je.amount_minor, 0),
        'Payout hold entry missing or does not match payout amount/currency'
    FROM finance.synthetic_payouts p
    LEFT JOIN finance.journal_entries je ON je.id = p.hold_entry_id
    WHERE (p_provider = 'all' OR p.provider = p_provider)
      AND (je.id IS NULL OR je.amount_minor <> p.amount OR je.currency <> p.currency);

    -- 3. Pending topups awaiting provider confirmation
    INSERT INTO finance.provider_reconciliation_discrepancies(
        run_id, provider, flow_kind, reference_key, discrepancy_kind,
        currency, expected_minor, ledger_minor, detail
    )
    SELECT
        run_row.id,
        t.provider,
        'topup',
        t.transfer_ref::text,
        'stale_pending_topup',
        t.currency,
        t.net,
        0,
        'Topup remains pending confirmation from payment provider'
    FROM finance.synthetic_topups t
    WHERE (p_provider = 'all' OR t.provider = p_provider)
      AND t.status = 'pending';

    -- 4. Confirmed topup ledger mismatches
    INSERT INTO finance.provider_reconciliation_discrepancies(
        run_id, provider, flow_kind, reference_key, discrepancy_kind,
        currency, expected_minor, ledger_minor, detail
    )
    SELECT
        run_row.id,
        t.provider,
        'topup',
        t.transfer_ref::text,
        'topup_ledger_mismatch',
        t.currency,
        t.net,
        coalesce(je.amount_minor, 0),
        'Confirmed topup ledger entry missing or does not match topup amount/currency'
    FROM finance.synthetic_topups t
    LEFT JOIN finance.journal_entries je ON je.id = t.entry_id
    WHERE (p_provider = 'all' OR t.provider = p_provider)
      AND t.status = 'confirmed'
      AND (je.id IS NULL OR je.currency <> t.currency OR (je.amount_minor <> t.net AND je.amount_minor <> t.gross));

    SELECT count(*)::integer INTO disc_count
    FROM finance.provider_reconciliation_discrepancies
    WHERE run_id = run_row.id;

    UPDATE finance.provider_reconciliation_runs
    SET discrepancy_count = disc_count,
        status = CASE WHEN disc_count > 0 THEN 'discrepancies_found' ELSE 'clean' END
    WHERE id = run_row.id
    RETURNING * INTO run_row;

    RETURN finance.provider_reconciliation_run_json(run_row);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.run_provider_reconciliation(subject uuid, p_run_date date, p_provider text, p_trigger_kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.run_provider_reconciliation(subject uuid, p_run_date date, p_provider text, p_trigger_kind text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_provider_reconciliation_runs(subject uuid, p_limit integer DEFAULT 20) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    lim integer := greatest(1, least(coalesce(p_limit, 20), 50));
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    RETURN coalesce((
        SELECT jsonb_agg(finance.provider_reconciliation_run_json(r) ORDER BY r.id DESC)
        FROM (
            SELECT * FROM finance.provider_reconciliation_runs
            ORDER BY id DESC
            LIMIT lim
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_provider_reconciliation_runs(subject uuid, p_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_provider_reconciliation_runs(subject uuid, p_limit integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.acknowledge_provider_reconciliation_discrepancy(subject uuid, target_id bigint, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_note text := btrim(coalesce(note, ''));
    d finance.provider_reconciliation_discrepancies%ROWTYPE;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF target_id IS NULL OR target_id < 1
       OR char_length(norm_note) NOT BETWEEN 3 AND 300
       OR norm_note ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO d
    FROM finance.provider_reconciliation_discrepancies
    WHERE id = target_id
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF d.acknowledged_at IS NOT NULL THEN
        IF d.acknowledged_by = actor AND d.acknowledgement_note = norm_note THEN
            RETURN finance.provider_reconciliation_discrepancy_json(d);
        END IF;
        RETURN '409'::jsonb;
    END IF;

    UPDATE finance.provider_reconciliation_discrepancies
    SET acknowledged_at = clock_timestamp(),
        acknowledged_by = actor,
        acknowledgement_note = norm_note
    WHERE id = target_id
    RETURNING * INTO d;

    RETURN finance.provider_reconciliation_discrepancy_json(d);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.acknowledge_provider_reconciliation_discrepancy(subject uuid, target_id bigint, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.acknowledge_provider_reconciliation_discrepancy(subject uuid, target_id bigint, note text) TO scope_runtime;
