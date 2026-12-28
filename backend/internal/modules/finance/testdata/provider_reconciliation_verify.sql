-- Verify Decision #293: Automated daily payment provider reconciliation.
-- Strictly read-only: NEVER mutates any account balance or journal entry.
BEGIN;

INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (915001), (915002);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('00000000-0000-4000-8000-000000915001', 915001), -- operator
    ('00000000-0000-4000-8000-000000915002', 915002); -- non-operator
INSERT INTO operators.operators(id, person_id, state) OVERRIDING SYSTEM VALUE VALUES (915001, 915001, 'active');

-- Seed one pending topup and one stale pending payout (bypass triggers cleanly only for fixture setup).
SET session_replication_role = replica;
INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor)
VALUES (915101, 'recon_payout_hold:915101', 'order_hold', 915101, 'YER', 2000);

INSERT INTO finance.synthetic_payouts(
    request_id, role, owner_subject, person_id, merchant_id, provider, wallet_ref, binding_version,
    currency, amount, hold_entry_id, created_at
) VALUES (
    '00000000-0000-4000-8000-000000915101', 'captain', '00000000-0000-4000-8000-000000915002',
    915002, NULL, 'synthetic-a', '00000000-0000-4000-8000-000000915201', 1,
    'YER', 2000, 915101, ('2026-12-25T10:00:00+03'::timestamptz)
);

INSERT INTO finance.synthetic_topups(
    provider, transfer_ref, wallet_ref, person_id, currency, gross, fee, net, status, entry_id
) VALUES (
    'synthetic-b', '00000000-0000-4000-8000-000000915301', '00000000-0000-4000-8000-000000915202',
    915002, 'YER', 1000, 50, 950, 'pending', NULL
);
SET session_replication_role = origin;

DO $test$
DECLARE
    je_before bigint;
    acc_before text;
    je_after bigint;
    acc_after text;
    res jsonb;
    res2 jsonb;
    disc_id bigint;
    ack_res jsonb;
BEGIN
    SELECT count(*) INTO je_before FROM finance.journal_entries;
    SELECT md5(coalesce(string_agg(id::text || ':' || balance_minor::text, ',' ORDER BY id), '')) INTO acc_before FROM finance.accounts;

    -- Non-operator rejected
    res := finance.run_provider_reconciliation('00000000-0000-4000-8000-000000915002', '2026-12-28', 'all', 'operator_manual');
    IF res <> '403'::jsonb THEN RAISE EXCEPTION 'Expected 403 for non-operator run, got %', res; END IF;
    res := finance.list_provider_reconciliation_runs('00000000-0000-4000-8000-000000915002', 10);
    IF res <> '403'::jsonb THEN RAISE EXCEPTION 'Expected 403 for non-operator list, got %', res; END IF;

    -- Scheduled daily run detects both stale pending payout and pending topup
    res := finance.run_provider_reconciliation(NULL, '2026-12-28', 'all', 'scheduled_daily');
    IF res->>'status' <> 'discrepancies_found' OR (res->>'discrepancyCount')::int < 2 THEN
        RAISE EXCEPTION 'Expected discrepancies_found with >=2 discrepancies, got %', res;
    END IF;

    -- Repeating scheduled daily run for same date & provider is idempotent
    res2 := finance.run_provider_reconciliation(NULL, '2026-12-28', 'all', 'scheduled_daily');
    IF res2->>'id' <> res->>'id' THEN
        RAISE EXCEPTION 'Expected idempotent scheduled run id %, got %', res->>'id', res2->>'id';
    END IF;

    -- Acknowledge first discrepancy with note; replay is idempotent; conflicting re-ack is 409
    SELECT (d->>'id')::bigint INTO disc_id FROM jsonb_array_elements(res->'discrepancies') d LIMIT 1;
    ack_res := finance.acknowledge_provider_reconciliation_discrepancy('00000000-0000-4000-8000-000000915001', disc_id, 'تم التحقق مع كشف المزود');
    IF ack_res->>'acknowledgementNote' <> 'تم التحقق مع كشف المزود' THEN
        RAISE EXCEPTION 'Unexpected ack result: %', ack_res;
    END IF;
    ack_res := finance.acknowledge_provider_reconciliation_discrepancy('00000000-0000-4000-8000-000000915001', disc_id, 'ملاحظة مختلفة');
    IF ack_res <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 on conflicting re-ack, got %', ack_res;
    END IF;

    -- Strictly ZERO mutation to ledger entries or account balances
    SELECT count(*) INTO je_after FROM finance.journal_entries;
    SELECT md5(coalesce(string_agg(id::text || ':' || balance_minor::text, ',' ORDER BY id), '')) INTO acc_after FROM finance.accounts;
    IF je_after <> je_before OR acc_after <> acc_before THEN
        RAISE EXCEPTION 'Reconciliation mutated ledger/balances! before=(%,%) after=(%,%)', je_before, acc_before, je_after, acc_after;
    END IF;
END;
$test$;

ROLLBACK;
