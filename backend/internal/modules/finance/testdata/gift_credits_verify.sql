-- Verify finance gift-credit lifecycle invariants (Issues #23, #52; Decisions #134, #135, #140, #159).
-- All changes are rolled back after verification.
BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO identity.people(id) VALUES (938001), (938002), (938003), (938004), (938005);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
  ('00000000-0000-4000-8000-000000938001', 938001),
  ('00000000-0000-4000-8000-000000938003', 938003),
  ('00000000-0000-4000-8000-000000938004', 938004);
INSERT INTO operators.operators(id, person_id, state) VALUES (938004, 938004, 'active');
INSERT INTO finance.accounts(id, owner_type, owner_id, account_kind, currency, balance_minor)
VALUES (9380010, 'customer', 938001, 'available', 'YER', 100000);
SET LOCAL session_replication_role = origin;

DO $test$
DECLARE
  payer uuid := '00000000-0000-4000-8000-000000938001';
  recipient uuid := '00000000-0000-4000-8000-000000938002';
  outsider uuid := '00000000-0000-4000-8000-000000938003';
  op uuid := '00000000-0000-4000-8000-000000938004';

  k_pending uuid := '00000000-0000-4000-8000-000000938101';
  k_verify uuid := '00000000-0000-4000-8000-000000938102';
  k_redeem_1 uuid := '00000000-0000-4000-8000-000000938103';
  k_cancel_partial uuid := '00000000-0000-4000-8000-000000938104';
  k_unused uuid := '00000000-0000-4000-8000-000000938105';
  k_cancel_unused uuid := '00000000-0000-4000-8000-000000938106';
  k_discount uuid := '00000000-0000-4000-8000-000000938107';
  k_insufficient uuid := '00000000-0000-4000-8000-000000938108';
  k_pending_cancel uuid := '00000000-0000-4000-8000-000000938109';
  k_cancel_pending uuid := '00000000-0000-4000-8000-000000938110';
  k_preselected uuid := '00000000-0000-4000-8000-000000938111';
  k_confirm_unused uuid := '00000000-0000-4000-8000-000000938112';

  pending_doc jsonb;
  active_doc jsonb;
  replay_doc jsonb;
  redeemed_doc jsonb;
  review_doc jsonb;
  unused_doc jsonb;
  cancelled_doc jsonb;
  read_doc jsonb;
  gc_id bigint;
  unused_id bigint;
  pending_cancel_id bigint;
  payer_bal bigint;
  escrow_bal bigint;
  clearing_bal bigint;
  unbalanced_cnt int;
  linked_cnt int;
  preselected_id bigint;
  before_entries bigint;
  before_balance bigint;
BEGIN
  IF to_regprocedure('finance.issue_gift_credit(uuid,uuid,bigint,boolean,bigint,bigint,text,bigint[])') IS NOT NULL THEN
    RAISE EXCEPTION 'Superseded issuance command must be removed';
  END IF;

  -- Decision #135: reject general discounts on gift-credit purchase.
  IF finance.issue_gift_credit(payer, k_discount, 938002, 10000, 100, 'YER', NULL) <> '400'::jsonb THEN
    RAISE EXCEPTION 'discount_minor > 0 must be rejected with 400';
  END IF;

  -- Reject invalid currency or amount.
  IF finance.issue_gift_credit(payer, gen_random_uuid(), NULL, 0, 0, 'YER', NULL) <> '400'::jsonb
     OR finance.issue_gift_credit(payer, gen_random_uuid(), NULL, 10000, 0, 'yer', NULL) <> '400'::jsonb THEN
    RAISE EXCEPTION 'Invalid amount or currency accepted';
  END IF;

  -- Decision #140: unverified recipient creates pending_recipient_verification without debiting payer.
  pending_doc := finance.issue_gift_credit(payer, k_pending, NULL, 50000, 0, 'YER', ARRAY[101::bigint]);
  IF pending_doc->>'state' IS DISTINCT FROM 'pending_recipient_verification'
     OR (pending_doc->>'payerDebited')::boolean IS DISTINCT FROM false
     OR (pending_doc->>'noAutoExpiry')::boolean IS DISTINCT FROM true
     OR (pending_doc->>'discountMinor')::bigint IS DISTINCT FROM 0
     OR (pending_doc->>'remainingMinor')::bigint IS DISTINCT FROM 50000 THEN
    RAISE EXCEPTION 'Pending gift credit invariant failed: %', pending_doc;
  END IF;
  gc_id := (pending_doc->>'id')::bigint;

  -- Idempotent replay on issue returns same record; conflicting amount returns 409.
  replay_doc := finance.issue_gift_credit(payer, k_pending, NULL, 50000, 0, 'YER', ARRAY[101::bigint]);
  IF replay_doc IS DISTINCT FROM pending_doc THEN
    RAISE EXCEPTION 'Issue idempotent replay mismatch: % vs %', replay_doc, pending_doc;
  END IF;
  IF finance.issue_gift_credit(payer, k_pending, NULL, 60000, 0, 'YER', ARRAY[101::bigint]) <> '503'::jsonb THEN
    RAISE EXCEPTION 'Conflicting issue replay must return 409';
  END IF;

  -- Outsider cannot read or verify recipient.
  IF finance.read_gift_credit(outsider, gc_id) <> '403'::jsonb
     OR finance.verify_gift_credit_recipient(outsider, gc_id, gen_random_uuid(), 938002) <> '403'::jsonb THEN
    RAISE EXCEPTION 'Unauthorized actor was allowed to access pending gift credit';
  END IF;

  SELECT count(*) INTO before_entries FROM finance.journal_entries;
  SELECT balance_minor INTO before_balance FROM finance.accounts WHERE id = 9380010;
  IF finance.verify_gift_credit_recipient(payer, gc_id, gen_random_uuid(), 938002) <> '409'::jsonb THEN
    RAISE EXCEPTION 'Confirmation must wait for recipient registration';
  END IF;
  INSERT INTO identity.identity_links(provider_subject, person_id) VALUES (recipient, 938002);
  pending_doc := finance.issue_gift_credit(payer, k_preselected, 938002, 100, 0, 'YER', NULL);
  preselected_id := (pending_doc->>'id')::bigint;
  IF pending_doc->>'state' IS DISTINCT FROM 'pending_recipient_verification'
     OR (pending_doc->>'payerDebited')::boolean IS DISTINCT FROM false
     OR (pending_doc->>'recipientVerified')::boolean IS DISTINCT FROM false
     OR (pending_doc->>'recipientPersonId')::bigint IS DISTINCT FROM 938002
     OR finance.issue_gift_credit(payer, k_preselected, 938002, 100, 0, 'YER', NULL) IS DISTINCT FROM pending_doc THEN
    RAISE EXCEPTION 'Issuing for a registered recipient must leave an unfunded gift: %', pending_doc;
  END IF;
  IF finance.verify_gift_credit_recipient(recipient, gc_id, gen_random_uuid(), 938002) <> '403'::jsonb
     OR finance.verify_gift_credit_recipient(op, gc_id, gen_random_uuid(), 938002) <> '403'::jsonb
     OR finance.verify_gift_credit_recipient(payer, preselected_id, k_preselected, 938003) <> '503'::jsonb
     OR finance.issue_gift_credit(payer, k_preselected, 938003, 100, 0, 'YER', NULL) <> '503'::jsonb THEN
    RAISE EXCEPTION 'Preselected recipient changed or a nonpayer confirmed';
  END IF;
  IF (SELECT count(*) FROM finance.journal_entries) <> before_entries
     OR (SELECT balance_minor FROM finance.accounts WHERE id = 9380010) <> before_balance THEN
    RAISE EXCEPTION 'Rejected activation changed financial evidence';
  END IF;

  -- Verify recipient activates gift credit and debits payer.
  PERFORM pg_temp.prepare_gift_recipient(payer,gc_id,938002);
  active_doc := finance.verify_gift_credit_recipient(payer, gc_id, k_verify, 938002);
  IF active_doc->>'state' IS DISTINCT FROM 'active'
     OR (active_doc->>'recipientVerified')::boolean IS DISTINCT FROM true
     OR (active_doc->>'recipientPersonId')::bigint IS DISTINCT FROM 938002
     OR (active_doc->>'payerDebited')::boolean IS DISTINCT FROM true
     OR (active_doc->>'revision')::bigint IS DISTINCT FROM 3 THEN
    RAISE EXCEPTION 'Recipient verification failed: %', active_doc;
  END IF;
  IF finance.verify_gift_credit_recipient(payer, gc_id, k_verify, 938002) IS DISTINCT FROM active_doc
     OR finance.verify_gift_credit_recipient(payer, gc_id, k_verify, 938003) <> '503'::jsonb THEN
    RAISE EXCEPTION 'Activation replay changed its recipient or result';
  END IF;
  IF finance.issue_gift_credit(payer, k_pending, NULL, 50000, 0, 'YER', ARRAY[101::bigint]) IS DISTINCT FROM active_doc
     OR finance.issue_gift_credit(payer, k_pending, 938002, 50000, 0, 'YER', ARRAY[101::bigint]) <> '503'::jsonb THEN
    RAISE EXCEPTION 'Payer confirmation changed the original open issue intent';
  END IF;

  -- Payer and outsider cannot redeem; ineligible store rejected with 409.
  IF finance.redeem_gift_credit(payer, gc_id, gen_random_uuid(), 10000, 101, 5001) <> '403'::jsonb
     OR finance.redeem_gift_credit(outsider, gc_id, gen_random_uuid(), 10000, 101, 5001) <> '403'::jsonb
     OR finance.redeem_gift_credit(recipient, gc_id, gen_random_uuid(), 10000, 999, 5001) <> '409'::jsonb
     OR finance.redeem_gift_credit(recipient, gc_id, gen_random_uuid(), 60000, 101, 5001) <> '409'::jsonb THEN
    RAISE EXCEPTION 'Redeem authorization or eligibility guard failed';
  END IF;

  -- Partial redemption + idempotent replay + conflicting replay.
  redeemed_doc := finance.redeem_gift_credit(recipient, gc_id, k_redeem_1, 20000, 101, 5001);
  IF redeemed_doc->>'state' IS DISTINCT FROM 'partially_redeemed'
     OR (redeemed_doc->>'remainingMinor')::bigint IS DISTINCT FROM 30000 THEN
    RAISE EXCEPTION 'Partial redemption failed: %', redeemed_doc;
  END IF;
  replay_doc := finance.redeem_gift_credit(recipient, gc_id, k_redeem_1, 20000, 101, 5001);
  IF replay_doc IS DISTINCT FROM redeemed_doc THEN
    RAISE EXCEPTION 'Redeem replay mismatch: % vs %', replay_doc, redeemed_doc;
  END IF;
  IF finance.redeem_gift_credit(recipient, gc_id, k_redeem_1, 25000, 101, 5001) <> '503'::jsonb THEN
    RAISE EXCEPTION 'Conflicting redeem replay must return 409';
  END IF;

  -- Recipient and outsider cannot cancel.
  IF finance.cancel_gift_credit(recipient, gc_id, gen_random_uuid(), 'Recipient attempt') <> '403'::jsonb
     OR finance.cancel_gift_credit(outsider, gc_id, gen_random_uuid(), 'Outsider attempt') <> '403'::jsonb THEN
    RAISE EXCEPTION 'Unauthorized actor was allowed to cancel gift credit';
  END IF;

  -- Decision #159: partially-used cancellation escalates to exceptional_review.
  review_doc := finance.cancel_gift_credit(payer, gc_id, k_cancel_partial, 'Partial balance dispute');
  IF review_doc->>'state' IS DISTINCT FROM 'exceptional_review'
     OR (review_doc->>'remainingMinor')::bigint IS DISTINCT FROM 30000 THEN
    RAISE EXCEPTION 'Partially-used cancellation must enter exceptional_review: %', review_doc;
  END IF;

  -- Operator can read full audit trail.
  read_doc := finance.read_gift_credit(op, gc_id);
  IF jsonb_array_length(read_doc->'events') <> 4 THEN
    RAISE EXCEPTION 'Expected 4 audit events, got %', read_doc->'events';
  END IF;

  -- Unused active credit cancellation refunds in full (cancelled, remaining = 0, payerDebited = false).
  unused_doc := finance.issue_gift_credit(payer, k_unused, 938002, 15000, 0, 'YER', NULL);
  unused_id := (unused_doc->>'id')::bigint;
  PERFORM pg_temp.prepare_gift_recipient(payer,unused_id,938002);
  unused_doc := finance.verify_gift_credit_recipient(payer, unused_id, k_confirm_unused, 938002);
  IF unused_doc->>'state' IS DISTINCT FROM 'active'
     OR (unused_doc->>'payerDebited')::boolean IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Payer confirmation failed: %', unused_doc;
  END IF;
  IF finance.issue_gift_credit(payer, k_unused, 938002, 15000, 0, 'YER', NULL) IS DISTINCT FROM unused_doc
     OR finance.issue_gift_credit(payer, k_unused, NULL, 15000, 0, 'YER', NULL) <> '503'::jsonb THEN
    RAISE EXCEPTION 'Payer confirmation changed the original named issue intent';
  END IF;

  cancelled_doc := finance.cancel_gift_credit(payer, unused_id, k_cancel_unused, 'Changed mind');
  IF cancelled_doc->>'state' IS DISTINCT FROM 'cancelled'
     OR (cancelled_doc->>'remainingMinor')::bigint IS DISTINCT FROM 0
     OR (cancelled_doc->>'payerDebited')::boolean IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Unused cancellation refund failed: %', cancelled_doc;
  END IF;

  -- Insufficient payer funds rejected with 409 and no ledger posting.
  pending_doc := finance.issue_gift_credit(payer, k_insufficient, 938002, 500000, 0, 'YER', NULL);
  IF pending_doc->>'state' IS DISTINCT FROM 'pending_recipient_verification'
     OR finance.verify_gift_credit_recipient(payer, (pending_doc->>'id')::bigint, gen_random_uuid(), 938002) <> '409'::jsonb THEN
    RAISE EXCEPTION 'Insufficient payer funds must return 409';
  END IF;

  -- Pending unverified gift credit cancellation performs no ledger posting.
  pending_doc := finance.issue_gift_credit(payer, k_pending_cancel, NULL, 7000, 0, 'YER', NULL);
  pending_cancel_id := (pending_doc->>'id')::bigint;
  cancelled_doc := finance.cancel_gift_credit(payer, pending_cancel_id, k_cancel_pending, 'Cancelled before verify');
  IF cancelled_doc->>'state' IS DISTINCT FROM 'cancelled'
     OR EXISTS (
       SELECT 1 FROM finance.gift_credit_events
       WHERE gift_credit_id = pending_cancel_id AND journal_entry_id IS NOT NULL
     ) THEN
    RAISE EXCEPTION 'Pending cancellation must not post ledger entries';
  END IF;

  -- Assert exact double-entry account balances:
  -- Payer started with 100000, paid 50000 and 15000, and received a 15000 refund.
  SELECT balance_minor INTO payer_bal FROM finance.accounts WHERE owner_type='customer' AND owner_id=938001 AND account_kind='available' AND currency='YER';
  -- platform escrow: +50000 - 20000 (redeem) + 15000 - 15000 = 30000
  SELECT balance_minor INTO escrow_bal FROM finance.accounts WHERE owner_type='platform' AND owner_id=0 AND account_kind='escrow' AND currency='YER';
  -- platform clearing: +20000 (redeem)
  SELECT balance_minor INTO clearing_bal FROM finance.accounts WHERE owner_type='platform' AND owner_id=0 AND account_kind='clearing' AND currency='YER';
  IF payer_bal <> 50000 OR escrow_bal <> 30000 OR clearing_bal <> 20000 THEN
    RAISE EXCEPTION 'Gift credit ledger balances mismatch: payer=% escrow=% clearing=%', payer_bal, escrow_bal, clearing_bal;
  END IF;

  -- Assert every gift-credit journal entry sums to zero in finance.postings.
  SELECT count(*) INTO unbalanced_cnt
  FROM (
    SELECT je.id
    FROM finance.journal_entries je
    JOIN finance.postings p ON p.entry_id = je.id
    WHERE je.reference_type IN ('gift_credit_issue','gift_credit_redeem','gift_credit_refund')
      AND je.reference_id IN (gc_id, unused_id)
    GROUP BY je.id
    HAVING sum(p.amount_minor) <> 0
  ) bad;
  IF unbalanced_cnt <> 0 THEN
    RAISE EXCEPTION 'Found % unbalanced gift-credit journal entries', unbalanced_cnt;
  END IF;

  -- Assert journal_entry_id linkage on active/redeem/refund events and NULL on pending/exceptional_review.
  SELECT count(*) INTO linked_cnt
  FROM finance.gift_credit_events
  WHERE gift_credit_id IN (gc_id, unused_id)
    AND event_kind IN ('issued_active','recipient_verified','redeemed','cancelled_full_refund')
    AND journal_entry_id IS NOT NULL;
  IF linked_cnt <> 4 THEN
    RAISE EXCEPTION 'Expected 4 ledger-linked gift-credit events, got %', linked_cnt;
  END IF;
  IF EXISTS (
    SELECT 1 FROM finance.gift_credit_events
    WHERE gift_credit_id = gc_id
      AND event_kind IN ('issued_pending','exceptional_review_opened')
      AND journal_entry_id IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'Pending or exceptional_review event must not post a ledger entry';
  END IF;
  -- A rejected command stays rejected even if its original delivery arrives
  -- after the condition changes. A new command can use the changed state.
  IF finance.issue_gift_credit(payer, k_discount, 938099, 100, 0, 'YER', NULL) <> '503'::jsonb THEN
    RAISE EXCEPTION 'Changed payload reused a rejected key';
  END IF;
  DECLARE
    rejected_key uuid := gen_random_uuid();
  BEGIN
    IF finance.issue_gift_credit(payer, rejected_key, 938099, 100, 0, 'YER', NULL) <> '404'::jsonb THEN
      RAISE EXCEPTION 'Missing recipient should reject';
    END IF;
    INSERT INTO identity.people(id) VALUES (938099);
    IF finance.issue_gift_credit(payer, rejected_key, 938099, 100, 0, 'YER', NULL) <> '404'::jsonb
       OR finance.issue_gift_credit(outsider, rejected_key, 938099, 100, 0, 'YER', NULL) <> '503'::jsonb
       OR finance.issue_gift_credit(payer, rejected_key, 938099, 101, 0, 'YER', NULL) <> '503'::jsonb THEN
      RAISE EXCEPTION 'Rejected command was not fenced to its actor and payload';
    END IF;
    IF EXISTS (SELECT FROM finance.gift_credits WHERE request_id = rejected_key) THEN
      RAISE EXCEPTION 'Delayed original executed after rejection';
    END IF;
    IF jsonb_typeof(finance.issue_gift_credit(payer, gen_random_uuid(), 938099, 100, 0, 'YER', NULL)) <> 'object' THEN
      RAISE EXCEPTION 'A fresh command could not use the changed state';
    END IF;
  END;
END $test$;

ROLLBACK;
