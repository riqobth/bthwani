-- +goose Up

-- +goose StatementBegin
CREATE FUNCTION finance.fence_accounting_period(exclusive boolean) RETURNS void
    LANGUAGE plpgsql VOLATILE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION 'accounting period writes require read committed isolation' USING ERRCODE = '0A000';
    END IF;
    IF exclusive THEN
        PERFORM pg_advisory_xact_lock(hashtextextended('finance.accounting-periods', 0));
    ELSE
        PERFORM pg_advisory_xact_lock_shared(hashtextextended('finance.accounting-periods', 0));
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.fence_accounting_period(exclusive boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.guard_accounting_period_insert() RETURNS trigger
    LANGUAGE plpgsql VOLATILE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    PERFORM finance.fence_accounting_period(true);
    IF EXISTS (
        SELECT FROM finance.accounting_periods ap
        WHERE ap.period_key = NEW.period_key OR (ap.starts_at < NEW.ends_at AND ap.ends_at > NEW.starts_at)
    ) THEN
        RAISE EXCEPTION 'accounting period overlaps a closed period' USING ERRCODE = '23P01';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_accounting_period_insert() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.guard_closed_period_journal() RETURNS trigger
    LANGUAGE plpgsql VOLATILE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    PERFORM finance.fence_accounting_period(false);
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
CREATE OR REPLACE FUNCTION finance.guard_closed_period_postings() RETURNS trigger
    LANGUAGE plpgsql VOLATILE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    old_entry bigint;
    new_entry bigint;
BEGIN
    PERFORM finance.fence_accounting_period(false);
    IF TG_OP IN ('UPDATE', 'DELETE') THEN old_entry := OLD.entry_id; END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN new_entry := NEW.entry_id; END IF;
    IF EXISTS (
        SELECT FROM finance.journal_entries je
        JOIN finance.accounting_periods ap ON ap.starts_at <= je.created_at AND je.created_at < ap.ends_at
        WHERE je.id IN (old_entry, new_entry)
    ) THEN
        RAISE EXCEPTION 'posting belongs to a closed accounting period' USING ERRCODE = '40001';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_closed_period_postings() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.lock_accounting_period(subject uuid, request_key uuid, p_key text, p_starts timestamp with time zone, p_ends timestamp with time zone, note text) RETURNS jsonb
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
    PERFORM finance.fence_accounting_period(true);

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
CREATE OR REPLACE FUNCTION finance.post_period_adjustment(subject uuid, request_key uuid, original_entry bigint, debit_acc bigint, credit_acc bigint, amount bigint, adj_reason text) RETURNS jsonb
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
    BEGIN
        INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor, created_at)
        VALUES (new_entry_id, 'period_adjustment:' || request_key::text, 'period_adjustment', original_entry, orig_entry.currency, amount, now_ts);
    EXCEPTION WHEN serialization_failure THEN
        RETURN '409'::jsonb;
    END;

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
