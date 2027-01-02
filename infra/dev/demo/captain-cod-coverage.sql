-- Synthetic local development seed: ensure a YER captain pay policy exists
-- and Captain 7102 has initial COD coverage so cash/mixed orders can be
-- accepted and completed immediately after a fresh local market reset.
DO $$
DECLARE
 op uuid;
 entry_id bigint;
 captain_acc bigint;
 clearing_acc bigint;
 seed_key text := 'synthetic_captain_cod_seed:7102:YER';
 seed_minor bigint := 10000;
 temporary_grant boolean := false;
BEGIN
 IF NOT EXISTS (SELECT FROM identity.people WHERE id = 7102) THEN
  RETURN;
 END IF;
 SELECT l.provider_subject INTO op
   FROM identity.identity_links l
   JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
  WHERE l.person_id = 5;
 IF op IS NOT NULL AND NOT EXISTS (
   SELECT FROM finance.synthetic_captain_pay_policies WHERE currency = 'YER'
 ) THEN
  INSERT INTO finance.synthetic_captain_pay_approvers(person_id, enabled)
  VALUES (5, true)
  ON CONFLICT DO NOTHING;
  temporary_grant := FOUND;
  PERFORM finance.approve_captain_pay_policy(op, '00000000-0000-4000-8000-00000000c0d1', 'YER', 150);
  IF temporary_grant THEN
   DELETE FROM finance.synthetic_captain_pay_approvers WHERE person_id = 5;
  END IF;
 END IF;

 IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = seed_key) THEN
  RETURN;
 END IF;
 captain_acc := finance.ensure_account('captain', 7102, 'available', 'YER');
 clearing_acc := finance.ensure_account('platform', 0, 'clearing', 'YER');
 IF (SELECT balance_minor FROM finance.accounts WHERE id = captain_acc) > 0 THEN
  RETURN;
 END IF;
 entry_id := nextval('finance.entry_ids');
 INSERT INTO finance.journal_entries(id, idempotency_key, reference_type, reference_id, currency, amount_minor)
 VALUES (entry_id, seed_key, 'topup', 7102, 'YER', seed_minor);
 INSERT INTO finance.postings(entry_id, account_id, amount_minor)
 VALUES (entry_id, clearing_acc, -seed_minor), (entry_id, captain_acc, seed_minor);
 UPDATE finance.accounts SET balance_minor = balance_minor - seed_minor WHERE id = clearing_acc;
 UPDATE finance.accounts SET balance_minor = balance_minor + seed_minor WHERE id = captain_acc;
END;
$$;
