-- Verify finance gift-credit lifecycle invariants (Issues #23, #52; Decisions #134, #135, #140, #159).
-- All changes are rolled back after verification.
BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO identity.people(id) VALUES (938001), (938002), (938003), (938004);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
  ('00000000-0000-4000-8000-000000938001', 938001),
  ('00000000-0000-4000-8000-000000938002', 938002),
  ('00000000-0000-4000-8000-000000938003', 938003),
  ('00000000-0000-4000-8000-000000938004', 938004);
INSERT INTO operators.operators(id, person_id, state) VALUES (938004, 938004, 'active');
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
BEGIN
  -- Decision #135: reject general discounts on gift-credit purchase.
  IF finance.issue_gift_credit(payer, k_discount, 938002, true, 10000, 100, 'YER', NULL) <> '400'::jsonb THEN
    RAISE EXCEPTION 'discount_minor > 0 must be rejected with 400';
  END IF;

  -- Reject invalid currency or amount.
  IF finance.issue_gift_credit(payer, k_discount, NULL, false, 0, 0, 'YER', NULL) <> '400'::jsonb
     OR finance.issue_gift_credit(payer, k_discount, NULL, false, 10000, 0, 'yer', NULL) <> '400'::jsonb THEN
    RAISE EXCEPTION 'Invalid amount or currency accepted';
  END IF;

  -- Decision #140: unverified recipient creates pending_recipient_verification without debiting payer.
  pending_doc := finance.issue_gift_credit(payer, k_pending, NULL, false, 50000, 0, 'YER', ARRAY[101::bigint]);
  IF pending_doc->>'state' IS DISTINCT FROM 'pending_recipient_verification'
     OR (pending_doc->>'payerDebited')::boolean IS DISTINCT FROM false
     OR (pending_doc->>'noAutoExpiry')::boolean IS DISTINCT FROM true
     OR (pending_doc->>'discountMinor')::bigint IS DISTINCT FROM 0
     OR (pending_doc->>'remainingMinor')::bigint IS DISTINCT FROM 50000 THEN
    RAISE EXCEPTION 'Pending gift credit invariant failed: %', pending_doc;
  END IF;
  gc_id := (pending_doc->>'id')::bigint;

  -- Idempotent replay on issue returns same record; conflicting amount returns 409.
  replay_doc := finance.issue_gift_credit(payer, k_pending, NULL, false, 50000, 0, 'YER', ARRAY[101::bigint]);
  IF replay_doc IS DISTINCT FROM pending_doc THEN
    RAISE EXCEPTION 'Issue idempotent replay mismatch: % vs %', replay_doc, pending_doc;
  END IF;
  IF finance.issue_gift_credit(payer, k_pending, NULL, false, 60000, 0, 'YER', ARRAY[101::bigint]) <> '409'::jsonb THEN
    RAISE EXCEPTION 'Conflicting issue replay must return 409';
  END IF;

  -- Outsider cannot read or verify recipient.
  IF finance.read_gift_credit(outsider, gc_id) <> '403'::jsonb
     OR finance.verify_gift_credit_recipient(outsider, gc_id, k_verify, 938002) <> '403'::jsonb THEN
    RAISE EXCEPTION 'Unauthorized actor was allowed to access pending gift credit';
  END IF;

  -- Verify recipient activates gift credit and debits payer.
  active_doc := finance.verify_gift_credit_recipient(payer, gc_id, k_verify, 938002);
  IF active_doc->>'state' IS DISTINCT FROM 'active'
     OR (active_doc->>'recipientVerified')::boolean IS DISTINCT FROM true
     OR (active_doc->>'recipientPersonId')::bigint IS DISTINCT FROM 938002
     OR (active_doc->>'payerDebited')::boolean IS DISTINCT FROM true
     OR (active_doc->>'revision')::bigint IS DISTINCT FROM 2 THEN
    RAISE EXCEPTION 'Recipient verification failed: %', active_doc;
  END IF;

  -- Payer and outsider cannot redeem; ineligible store rejected with 409.
  IF finance.redeem_gift_credit(payer, gc_id, k_redeem_1, 10000, 101, 5001) <> '403'::jsonb
     OR finance.redeem_gift_credit(outsider, gc_id, k_redeem_1, 10000, 101, 5001) <> '403'::jsonb
     OR finance.redeem_gift_credit(recipient, gc_id, k_redeem_1, 10000, 999, 5001) <> '409'::jsonb
     OR finance.redeem_gift_credit(recipient, gc_id, k_redeem_1, 60000, 101, 5001) <> '409'::jsonb THEN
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
  IF finance.redeem_gift_credit(recipient, gc_id, k_redeem_1, 25000, 101, 5001) <> '409'::jsonb THEN
    RAISE EXCEPTION 'Conflicting redeem replay must return 409';
  END IF;

  -- Recipient and outsider cannot cancel.
  IF finance.cancel_gift_credit(recipient, gc_id, k_cancel_partial, 'Recipient attempt') <> '403'::jsonb
     OR finance.cancel_gift_credit(outsider, gc_id, k_cancel_partial, 'Outsider attempt') <> '403'::jsonb THEN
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
  unused_doc := finance.issue_gift_credit(payer, k_unused, 938002, true, 15000, 0, 'YER', NULL);
  unused_id := (unused_doc->>'id')::bigint;
  IF unused_doc->>'state' IS DISTINCT FROM 'active'
     OR (unused_doc->>'payerDebited')::boolean IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'Active issue failed: %', unused_doc;
  END IF;

  cancelled_doc := finance.cancel_gift_credit(payer, unused_id, k_cancel_unused, 'Changed mind');
  IF cancelled_doc->>'state' IS DISTINCT FROM 'cancelled'
     OR (cancelled_doc->>'remainingMinor')::bigint IS DISTINCT FROM 0
     OR (cancelled_doc->>'payerDebited')::boolean IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Unused cancellation refund failed: %', cancelled_doc;
  END IF;
END $test$;

ROLLBACK;
