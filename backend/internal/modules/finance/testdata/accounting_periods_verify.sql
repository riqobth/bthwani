-- All changes are rolled back after verification.
BEGIN;

DO $test$
DECLARE
    op_sub uuid := '00000000-0000-4000-8000-000000000101';
    non_op uuid := '00000000-0000-4000-8000-000000902001';
    lock_req uuid := '00000000-0000-4000-8000-000000908001';
    adj_req uuid := '00000000-0000-4000-8000-000000908002';
    closed_entry_id bigint;
    open_entry_id bigint;
    acc_a bigint;
    acc_b bigint;
    p jsonb;
    p_replay jsonb;
    adj jsonb;
    adj_replay jsonb;
    blocked boolean;
BEGIN
    IF has_table_privilege('scope_runtime', 'finance.accounting_periods', 'SELECT')
       OR has_table_privilege('scope_runtime', 'finance.period_adjustments', 'SELECT')
       OR has_function_privilege('scope_runtime', 'finance.guard_accounting_periods()', 'EXECUTE') THEN
        RAISE EXCEPTION 'Private accounting period state exposed';
    END IF;

    IF finance.list_accounting_periods(non_op) IS DISTINCT FROM '403'::jsonb
       OR finance.lock_accounting_period(non_op, lock_req, '2026-01', '2026-01-01T00:00:00Z', '2026-02-01T00:00:00Z', 'Close Jan') IS DISTINCT FROM '403'::jsonb THEN
        RAISE EXCEPTION 'Non-operator accessed accounting period controls';
    END IF;

    IF finance.lock_accounting_period(op_sub, lock_req, '2099-01', '2099-01-01T00:00:00Z', '2099-02-01T00:00:00Z', 'Future') IS DISTINCT FROM '400'::jsonb THEN
        RAISE EXCEPTION 'Future period lock was allowed';
    END IF;

    acc_a := nextval('finance.account_ids');
    acc_b := nextval('finance.account_ids');
    INSERT INTO finance.accounts(id, owner_type, owner_id, account_kind, currency, balance_minor) VALUES
        (acc_a, 'platform', 0, 'clearing', 'YER', 0),
        (acc_b, 'platform', 0, 'revenue', 'YER', 1000);

    closed_entry_id := nextval('finance.entry_ids');
    INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor, created_at)
    VALUES (closed_entry_id, 'verify-closed-entry-1', 'topup', 1, 'YER', 500, '2026-01-15T12:00:00Z');
    INSERT INTO finance.postings(entry_id, account_id, amount_minor)
    VALUES (closed_entry_id, acc_a, -500), (closed_entry_id, acc_b, 500);

    open_entry_id := nextval('finance.entry_ids');
    INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor, created_at)
    VALUES (open_entry_id, 'verify-open-entry-1', 'topup', 2, 'YER', 200, clock_timestamp());
    INSERT INTO finance.postings(entry_id, account_id, amount_minor)
    VALUES (open_entry_id, acc_a, -200), (open_entry_id, acc_b, 200);

    -- Lock January 2026
    p := finance.lock_accounting_period(op_sub, lock_req, '2026-01', '2026-01-01T00:00:00Z', '2026-02-01T00:00:00Z', 'Close Jan 2026');
    p_replay := finance.lock_accounting_period(op_sub, lock_req, '2026-01', '2026-01-01T00:00:00Z', '2026-02-01T00:00:00Z', 'Close Jan 2026');
    IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR p IS DISTINCT FROM p_replay OR p->>'status' IS DISTINCT FROM 'closed' THEN
        RAISE EXCEPTION 'Period lock or replay failed: %', p;
    END IF;
    IF finance.lock_accounting_period(op_sub, '00000000-0000-4000-8000-000000908009', '2026-01', '2026-01-01T00:00:00Z', '2026-02-01T00:00:00Z', 'Dup') IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'Duplicate/overlapping period lock was allowed';
    END IF;

    -- Period lock row itself is immutable
    blocked := false;
    BEGIN
        UPDATE finance.accounting_periods SET lock_note = 'Tamper' WHERE request_id = lock_req;
    EXCEPTION WHEN serialization_failure THEN blocked := true;
    END;
    IF NOT blocked THEN RAISE EXCEPTION 'Accounting period lock row was mutable'; END IF;

    -- Inserting into closed period fails
    blocked := false;
    BEGIN
        INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor, created_at)
        VALUES (nextval('finance.entry_ids'), 'verify-closed-insert', 'topup', 3, 'YER', 100, '2026-01-20T00:00:00Z');
    EXCEPTION WHEN serialization_failure THEN blocked := true;
    END;
    IF NOT blocked THEN RAISE EXCEPTION 'Insert into closed period succeeded'; END IF;

    -- Updating closed period entry fails
    blocked := false;
    BEGIN
        UPDATE finance.journal_entries SET amount_minor = 600 WHERE id = closed_entry_id;
    EXCEPTION WHEN serialization_failure THEN blocked := true;
    END;
    IF NOT blocked THEN RAISE EXCEPTION 'Update of closed period entry succeeded'; END IF;

    -- Deleting closed period posting fails
    blocked := false;
    BEGIN
        DELETE FROM finance.postings WHERE entry_id = closed_entry_id;
    EXCEPTION WHEN serialization_failure THEN blocked := true;
    END;
    IF NOT blocked THEN RAISE EXCEPTION 'Delete of closed period posting succeeded'; END IF;

    blocked := false;
    BEGIN
        UPDATE finance.postings SET entry_id = open_entry_id
        WHERE entry_id = closed_entry_id AND account_id = acc_a;
    EXCEPTION WHEN serialization_failure THEN blocked := true;
    END;
    IF NOT blocked THEN RAISE EXCEPTION 'Posting moved out of closed period'; END IF;

    blocked := false;
    BEGIN
        UPDATE finance.postings SET entry_id = closed_entry_id
        WHERE entry_id = open_entry_id AND account_id = acc_a;
    EXCEPTION WHEN serialization_failure THEN blocked := true;
    END;
    IF NOT blocked THEN RAISE EXCEPTION 'Posting moved into closed period'; END IF;

    -- Adjustment referencing an open-period entry is rejected (409)
    IF finance.post_period_adjustment(op_sub, '00000000-0000-4000-8000-000000908010', open_entry_id, acc_a, acc_b, 100, 'Open ref') IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'Adjustment against open-period entry was allowed';
    END IF;

    -- Valid adjustment in open period referencing closed entry succeeds & replays
    adj := finance.post_period_adjustment(op_sub, adj_req, closed_entry_id, acc_a, acc_b, 100, 'Correction in open period');
    adj_replay := finance.post_period_adjustment(op_sub, adj_req, closed_entry_id, acc_a, acc_b, 100, 'Correction in open period');
    IF jsonb_typeof(adj) IS DISTINCT FROM 'object' OR adj IS DISTINCT FROM adj_replay OR (adj->>'originalEntryId')::bigint <> closed_entry_id THEN
        RAISE EXCEPTION 'Period adjustment or replay failed: %', adj;
    END IF;
    IF (SELECT balance_minor FROM finance.accounts WHERE id = acc_a) <> -100
       OR (SELECT balance_minor FROM finance.accounts WHERE id = acc_b) <> 1100 THEN
        RAISE EXCEPTION 'Period adjustment did not update balances correctly';
    END IF;
    IF (SELECT reference_type FROM finance.journal_entries WHERE id = (adj->>'entryId')::bigint) <> 'period_adjustment' THEN
        RAISE EXCEPTION 'Period adjustment entry missing reference_type';
    END IF;
END;
$test$;
ROLLBACK;

BEGIN ISOLATION LEVEL REPEATABLE READ;
DO $test$
DECLARE
    blocked boolean := false;
BEGIN
    BEGIN
        INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor)
        VALUES (nextval('finance.entry_ids'), 'verify-isolation-entry', 'topup', 1, 'YER', 100);
    EXCEPTION WHEN feature_not_supported THEN blocked := true;
    END;
    IF NOT blocked THEN RAISE EXCEPTION 'Snapshot isolation write was allowed'; END IF;
    blocked := false;
    BEGIN
        PERFORM finance.lock_accounting_period(
            '00000000-0000-4000-8000-000000000101',
            '00000000-0000-4000-8000-000000908099',
            '2026-03', '2026-03-01T00:00:00Z', '2026-04-01T00:00:00Z', 'Isolation test'
        );
    EXCEPTION WHEN feature_not_supported THEN blocked := true;
    END;
    IF NOT blocked THEN RAISE EXCEPTION 'Snapshot isolation closure was allowed'; END IF;
END;
$test$;
ROLLBACK;
