-- +goose Up
SET LOCAL check_function_bodies = off;

ALTER TABLE finance.journal_entries
    DROP CONSTRAINT journal_entries_reference_type_check,
    ADD CONSTRAINT journal_entries_reference_type_check CHECK (
        reference_type = ANY (ARRAY[
            'topup'::text, 'order_hold'::text, 'order_release'::text, 'order_settle'::text,
            'cod_collect'::text, 'cod_handover'::text, 'payout_hold'::text, 'payout_release'::text,
            'payout_settle'::text, 'captain_earn'::text, 'order_refund'::text, 'period_adjustment'::text
        ])
    );

CREATE TABLE finance.accounting_periods (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    period_key text NOT NULL UNIQUE,
    starts_at timestamp with time zone NOT NULL,
    ends_at timestamp with time zone NOT NULL,
    status text DEFAULT 'closed'::text NOT NULL,
    locked_by bigint NOT NULL REFERENCES identity.people(id),
    locked_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    lock_note text NOT NULL,
    request_id uuid NOT NULL UNIQUE,
    intent jsonb NOT NULL,
    result jsonb NOT NULL,
    CONSTRAINT accounting_periods_key_check CHECK (period_key ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'::text),
    CONSTRAINT accounting_periods_window_check CHECK (ends_at > starts_at),
    CONSTRAINT accounting_periods_status_check CHECK (status = 'closed'::text),
    CONSTRAINT accounting_periods_note_check CHECK ((char_length(lock_note) >= 1) AND (char_length(lock_note) <= 240) AND (lock_note = btrim(lock_note)) AND (lock_note !~ '[[:cntrl:]]'::text))
);

CREATE INDEX accounting_periods_window_idx ON finance.accounting_periods USING btree (starts_at, ends_at);

CREATE TABLE finance.period_adjustments (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE,
    entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id),
    original_entry_id bigint NOT NULL REFERENCES finance.journal_entries(id),
    closed_period_id bigint NOT NULL REFERENCES finance.accounting_periods(id),
    debit_account_id bigint NOT NULL REFERENCES finance.accounts(id),
    credit_account_id bigint NOT NULL REFERENCES finance.accounts(id),
    currency text NOT NULL,
    amount_minor bigint NOT NULL,
    reason text NOT NULL,
    posted_by bigint NOT NULL REFERENCES identity.people(id),
    posted_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    intent jsonb NOT NULL,
    result jsonb NOT NULL,
    CONSTRAINT period_adjustments_currency_check CHECK (currency ~ '^[A-Z]{3}$'::text),
    CONSTRAINT period_adjustments_amount_check CHECK ((amount_minor >= 1) AND (amount_minor <= 9007199254740991::bigint)),
    CONSTRAINT period_adjustments_reason_check CHECK ((char_length(reason) >= 1) AND (char_length(reason) <= 240) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text)),
    CONSTRAINT period_adjustments_distinct_accounts CHECK (debit_account_id <> credit_account_id)
);

CREATE INDEX period_adjustments_page_idx ON finance.period_adjustments USING btree (id DESC);

-- +goose StatementBegin
CREATE FUNCTION finance.guard_accounting_periods() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RAISE EXCEPTION 'accounting period lock is immutable' USING ERRCODE = '40001';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_accounting_periods() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.guard_closed_period_journal() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        IF EXISTS (
            SELECT FROM finance.accounting_periods ap
            WHERE ap.starts_at <= OLD.created_at AND OLD.created_at < ap.ends_at
        ) THEN
            RAISE EXCEPTION 'journal entry belongs to a closed accounting period' USING ERRCODE = '40001';
        END IF;
    END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        IF EXISTS (
            SELECT FROM finance.accounting_periods ap
            WHERE ap.starts_at <= NEW.created_at AND NEW.created_at < ap.ends_at
        ) THEN
            RAISE EXCEPTION 'cannot post journal entry into a closed accounting period' USING ERRCODE = '40001';
        END IF;
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_closed_period_journal() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.guard_closed_period_postings() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    target_entry_id bigint;
BEGIN
    target_entry_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.entry_id ELSE NEW.entry_id END;
    IF EXISTS (
        SELECT FROM finance.journal_entries je
        JOIN finance.accounting_periods ap
          ON ap.starts_at <= je.created_at AND je.created_at < ap.ends_at
        WHERE je.id = target_entry_id
    ) THEN
        RAISE EXCEPTION 'posting belongs to a closed accounting period' USING ERRCODE = '40001';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_closed_period_postings() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.accounting_period_json(p finance.accounting_periods) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', p.id,
        'periodKey', p.period_key,
        'startsAt', p.starts_at,
        'endsAt', p.ends_at,
        'status', p.status,
        'lockedBy', p.locked_by::text,
        'lockedAt', p.locked_at,
        'lockNote', p.lock_note,
        'requestId', p.request_id
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.accounting_period_json(p finance.accounting_periods) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.period_adjustment_json(a finance.period_adjustments) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', a.id,
        'requestId', a.request_id,
        'entryId', a.entry_id,
        'originalEntryId', a.original_entry_id,
        'closedPeriodId', a.closed_period_id,
        'debitAccountId', a.debit_account_id,
        'creditAccountId', a.credit_account_id,
        'currency', a.currency,
        'amountMinor', a.amount_minor,
        'reason', a.reason,
        'postedBy', a.posted_by::text,
        'postedAt', a.posted_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.period_adjustment_json(a finance.period_adjustments) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.list_accounting_periods(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        WHERE l.provider_subject = subject
    ) THEN
        RETURN '403'::jsonb;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(finance.accounting_period_json(p::finance.accounting_periods) ORDER BY p.ends_at DESC, p.id DESC)
        FROM finance.accounting_periods p
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_accounting_periods(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_accounting_periods(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.lock_accounting_period(subject uuid, request_key uuid, p_key text, p_starts timestamp with time zone, p_ends timestamp with time zone, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    prior finance.accounting_periods%ROWTYPE;
    new_id bigint;
    now_ts timestamptz := clock_timestamp();
    intent jsonb;
    res jsonb;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR p_key IS NULL OR p_key !~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
       OR p_starts IS NULL OR p_ends IS NULL OR p_ends <= p_starts OR p_ends > now_ts
       OR note IS NULL OR char_length(note) NOT BETWEEN 1 AND 240 OR note <> btrim(note) OR note ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    intent := jsonb_build_object('periodKey', p_key, 'startsAt', p_starts, 'endsAt', p_ends, 'lockNote', note);
    PERFORM pg_advisory_xact_lock(hashtextextended('finance.accounting-period:' || request_key::text, 0));
    PERFORM pg_advisory_xact_lock(hashtextextended('finance.accounting-periods', 0));

    SELECT * INTO prior FROM finance.accounting_periods WHERE request_id = request_key;
    IF FOUND THEN
        IF prior.locked_by = actor AND prior.intent = intent THEN RETURN prior.result; END IF;
        RETURN '409'::jsonb;
    END IF;

    IF EXISTS (
        SELECT FROM finance.accounting_periods ap
        WHERE ap.period_key = p_key OR (ap.starts_at < p_ends AND ap.ends_at > p_starts)
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    new_id := nextval(pg_get_serial_sequence('finance.accounting_periods', 'id'));
    res := jsonb_build_object(
        'id', new_id,
        'periodKey', p_key,
        'startsAt', p_starts,
        'endsAt', p_ends,
        'status', 'closed',
        'lockedBy', actor::text,
        'lockedAt', now_ts,
        'lockNote', note,
        'requestId', request_key
    );
    INSERT INTO finance.accounting_periods(id, period_key, starts_at, ends_at, status, locked_by, locked_at, lock_note, request_id, intent, result)
    OVERRIDING SYSTEM VALUE
    VALUES (new_id, p_key, p_starts, p_ends, 'closed', actor, now_ts, note, request_key, intent, res);
    RETURN res;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.lock_accounting_period(subject uuid, request_key uuid, p_key text, p_starts timestamp with time zone, p_ends timestamp with time zone, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.lock_accounting_period(subject uuid, request_key uuid, p_key text, p_starts timestamp with time zone, p_ends timestamp with time zone, note text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_period_adjustments(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NOT EXISTS (
        SELECT FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        WHERE l.provider_subject = subject
    ) THEN
        RETURN '403'::jsonb;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(finance.period_adjustment_json(a::finance.period_adjustments) ORDER BY a.id DESC)
        FROM (
            SELECT * FROM finance.period_adjustments
            WHERE before_id IS NULL OR id < before_id
            ORDER BY id DESC LIMIT 100
        ) a
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_period_adjustments(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_period_adjustments(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.post_period_adjustment(subject uuid, request_key uuid, original_entry bigint, debit_acc bigint, credit_acc bigint, amount bigint, adj_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    prior finance.period_adjustments%ROWTYPE;
    orig_entry finance.journal_entries%ROWTYPE;
    closed_period finance.accounting_periods%ROWTYPE;
    debit_row finance.accounts%ROWTYPE;
    credit_row finance.accounts%ROWTYPE;
    now_ts timestamptz := clock_timestamp();
    new_entry_id bigint;
    new_adj_id bigint;
    intent jsonb;
    res jsonb;
    acc_count integer;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR original_entry IS NULL OR original_entry < 1 OR original_entry > 9007199254740991
       OR debit_acc IS NULL OR debit_acc < 1 OR debit_acc > 9007199254740991
       OR credit_acc IS NULL OR credit_acc < 1 OR credit_acc > 9007199254740991
       OR debit_acc = credit_acc
       OR amount IS NULL OR amount < 1 OR amount > 9007199254740991
       OR adj_reason IS NULL OR char_length(adj_reason) NOT BETWEEN 1 AND 240 OR adj_reason <> btrim(adj_reason) OR adj_reason ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    intent := jsonb_build_object(
        'originalEntryId', original_entry,
        'debitAccountId', debit_acc,
        'creditAccountId', credit_acc,
        'amountMinor', amount,
        'reason', adj_reason
    );
    PERFORM pg_advisory_xact_lock(hashtextextended('finance.period-adjustment:' || request_key::text, 0));

    SELECT * INTO prior FROM finance.period_adjustments WHERE request_id = request_key;
    IF FOUND THEN
        IF prior.posted_by = actor AND prior.intent = intent THEN RETURN prior.result; END IF;
        RETURN '409'::jsonb;
    END IF;

    SELECT * INTO orig_entry FROM finance.journal_entries WHERE id = original_entry;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO closed_period FROM finance.accounting_periods ap
    WHERE ap.starts_at <= orig_entry.created_at AND orig_entry.created_at < ap.ends_at;
    IF NOT FOUND THEN RETURN '409'::jsonb; END IF;

    IF EXISTS (
        SELECT FROM finance.accounting_periods ap
        WHERE ap.starts_at <= now_ts AND now_ts < ap.ends_at
    ) THEN
        RETURN '409'::jsonb;
    END IF;

    -- Lock accounts in ascending ID order to avoid deadlocks.
    PERFORM 1 FROM finance.accounts WHERE id IN (debit_acc, credit_acc) ORDER BY id FOR UPDATE;
    GET DIAGNOSTICS acc_count = ROW_COUNT;
    IF acc_count <> 2 THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO debit_row FROM finance.accounts WHERE id = debit_acc;
    SELECT * INTO credit_row FROM finance.accounts WHERE id = credit_acc;
    IF debit_row.currency <> orig_entry.currency OR credit_row.currency <> orig_entry.currency THEN
        RETURN '409'::jsonb;
    END IF;
    IF debit_row.account_kind NOT IN ('clearing', 'expense') AND debit_row.balance_minor < amount THEN
        RETURN '409'::jsonb;
    END IF;

    new_entry_id := nextval('finance.entry_ids');
    INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor, created_at)
    VALUES (new_entry_id, 'period_adjustment:' || request_key::text, 'period_adjustment', original_entry, orig_entry.currency, amount, now_ts);

    INSERT INTO finance.postings(entry_id, account_id, amount_minor)
    VALUES (new_entry_id, debit_acc, -amount), (new_entry_id, credit_acc, amount);

    UPDATE finance.accounts SET balance_minor = balance_minor - amount WHERE id = debit_acc;
    UPDATE finance.accounts SET balance_minor = balance_minor + amount WHERE id = credit_acc;

    new_adj_id := nextval(pg_get_serial_sequence('finance.period_adjustments', 'id'));
    res := jsonb_build_object(
        'id', new_adj_id,
        'requestId', request_key,
        'entryId', new_entry_id,
        'originalEntryId', original_entry,
        'closedPeriodId', closed_period.id,
        'debitAccountId', debit_acc,
        'creditAccountId', credit_acc,
        'currency', orig_entry.currency,
        'amountMinor', amount,
        'reason', adj_reason,
        'postedBy', actor::text,
        'postedAt', now_ts
    );
    INSERT INTO finance.period_adjustments(
        id, request_id, entry_id, original_entry_id, closed_period_id,
        debit_account_id, credit_account_id, currency, amount_minor, reason,
        posted_by, posted_at, intent, result
    ) OVERRIDING SYSTEM VALUE VALUES (
        new_adj_id, request_key, new_entry_id, original_entry, closed_period.id,
        debit_acc, credit_acc, orig_entry.currency, amount, adj_reason,
        actor, now_ts, intent, res
    );
    RETURN res;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.post_period_adjustment(subject uuid, request_key uuid, original_entry bigint, debit_acc bigint, credit_acc bigint, amount bigint, adj_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.post_period_adjustment(subject uuid, request_key uuid, original_entry bigint, debit_acc bigint, credit_acc bigint, amount bigint, adj_reason text) TO scope_runtime;
