-- Exercise the same precondition used by migration 00538. All fixtures roll back.
BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO identity.people(id) VALUES (938011), (938012);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
  ('00000000-0000-4000-8000-000000938011', 938011),
  ('00000000-0000-4000-8000-000000938012', 938012);
INSERT INTO finance.accounts(id, owner_type, owner_id, account_kind, currency, balance_minor)
VALUES (9380110, 'customer', 938011, 'available', 'YER', 100000);
SET LOCAL session_replication_role = origin;

DO $test$
DECLARE
  payer uuid := '00000000-0000-4000-8000-000000938011';
  recipient uuid := '00000000-0000-4000-8000-000000938012';
  doc jsonb;
  active_id bigint;
  review_id bigint;
  pending_id bigint;
  full_id bigint;
  v_entry bigint;
BEGIN
  doc := finance.issue_gift_credit(payer, '00000000-0000-4000-8000-000000938021', 938012, 1000, 0, 'YER', NULL);
  active_id := (doc->>'id')::bigint;
  PERFORM pg_temp.prepare_gift_recipient(payer,active_id,938012);
  PERFORM finance.verify_gift_credit_recipient(payer, active_id, '00000000-0000-4000-8000-000000938031', 938012);
  doc := finance.issue_gift_credit(payer, '00000000-0000-4000-8000-000000938022', NULL, 1000, 0, 'YER', NULL);
  review_id := (doc->>'id')::bigint;
  PERFORM pg_temp.prepare_gift_recipient(payer,review_id,938012);
  PERFORM finance.verify_gift_credit_recipient(payer, review_id, '00000000-0000-4000-8000-000000938023', 938012);
  PERFORM finance.redeem_gift_credit(recipient, review_id, '00000000-0000-4000-8000-000000938024', 400, NULL, NULL);
  PERFORM finance.cancel_gift_credit(payer, review_id, '00000000-0000-4000-8000-000000938025', 'review');
  doc := finance.issue_gift_credit(payer, '00000000-0000-4000-8000-000000938026', NULL, 1000, 0, 'YER', NULL);
  pending_id := (doc->>'id')::bigint;
  PERFORM finance.cancel_gift_credit(payer, pending_id, '00000000-0000-4000-8000-000000938027', NULL);
  doc := finance.issue_gift_credit(payer, '00000000-0000-4000-8000-000000938028', 938012, 1000, 0, 'YER', NULL);
  full_id := (doc->>'id')::bigint;
  PERFORM pg_temp.prepare_gift_recipient(payer,full_id,938012);
  PERFORM finance.verify_gift_credit_recipient(payer, full_id, '00000000-0000-4000-8000-000000938032', 938012);
  PERFORM finance.redeem_gift_credit(recipient, full_id, '00000000-0000-4000-8000-000000938029', 1000, NULL, NULL);
  PERFORM finance.assert_gift_credit_ledger_continuity();

  SELECT journal_entry_id INTO v_entry FROM finance.gift_credit_events
  WHERE gift_credit_id = active_id AND event_kind = 'recipient_verified';
  BEGIN
    SET LOCAL session_replication_role = replica;
    UPDATE finance.gift_credit_events SET journal_entry_id = NULL WHERE gift_credit_id = active_id;
    PERFORM finance.assert_gift_credit_ledger_continuity();
    RAISE EXCEPTION 'Missing issuance evidence was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    SET LOCAL session_replication_role = replica;
    UPDATE finance.postings SET account_id = 9380110
    WHERE entry_id = v_entry AND amount_minor > 0;
    PERFORM finance.assert_gift_credit_ledger_continuity();
    RAISE EXCEPTION 'Wrong escrow account was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    SET LOCAL session_replication_role = replica;
    UPDATE finance.gift_credit_events SET journal_entry_id = NULL
    WHERE gift_credit_id = review_id AND event_kind = 'redeemed';
    PERFORM finance.assert_gift_credit_ledger_continuity();
    RAISE EXCEPTION 'Missing redemption evidence was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    SET LOCAL session_replication_role = replica;
    UPDATE finance.gift_credit_events SET remaining_after_minor = 599
    WHERE gift_credit_id = review_id AND event_kind = 'redeemed';
    PERFORM finance.assert_gift_credit_ledger_continuity();
    RAISE EXCEPTION 'Incorrect intermediate balance was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    SET LOCAL session_replication_role = replica;
    UPDATE finance.gift_credit_events SET journal_entry_id = v_entry
    WHERE gift_credit_id = pending_id AND event_kind = 'cancelled_full_refund';
    PERFORM finance.assert_gift_credit_ledger_continuity();
    RAISE EXCEPTION 'Unexpected journal link was accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  PERFORM finance.cancel_gift_credit(payer, active_id, '00000000-0000-4000-8000-000000938030', NULL);
  PERFORM finance.assert_gift_credit_ledger_continuity();
END;
$test$;
ROLLBACK;
