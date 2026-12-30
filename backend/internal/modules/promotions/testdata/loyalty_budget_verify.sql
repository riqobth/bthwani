-- Verify loyalty points scope separation, idempotent earn/redeem/reverse,
-- negative/insufficient balance rejection, and campaign budget fencing.
BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO identity.people(id) VALUES (940001), (940002), (940003);
INSERT INTO operators.operators(id, person_id, state) VALUES (940003, 940003, 'active');
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
  ('00000000-0000-4000-8000-000000940091', 940001),
  ('00000000-0000-4000-8000-000000940092', 940002),
  ('00000000-0000-4000-8000-000000940093', 940003);
INSERT INTO merchants.stores(id, name) VALUES (940010, 'Synthetic loyalty store'), (940011, 'Other synthetic loyalty store');
INSERT INTO commerce.orders(id, request_id, customer_person_id, store_id, status, currency, total_minor)
VALUES (940101, '00000000-0000-4000-8000-000000940101', 940001, 940010, 'pending', 'YER', 1000);
INSERT INTO promotions.campaign_budget_pools(campaign_key, funding_party, budget_limit_minor, reserved_minor, currency)
VALUES ('verify-budget-2026', 'platform', 1000, 0, 'YER');
SET LOCAL session_replication_role = origin;

DO $$
DECLARE
  r jsonb;
  acct jsonb;
  failed boolean;
  customer_subject constant uuid := '00000000-0000-4000-8000-000000940091';
  other_subject constant uuid := '00000000-0000-4000-8000-000000940092';
BEGIN
  -- 1. Earn platform points and verify idempotent replay.
  r := promotions.earn_loyalty_points(
    '00000000-0000-4000-8000-000000940001'::uuid,
    'platform', NULL, 940001, 100, 'platform', NULL
  );
  IF (r->>'replayed')::boolean IS DISTINCT FROM false
     OR (r->'account'->>'pointsBalance')::bigint IS DISTINCT FROM 100
     OR (r->'account'->>'programScope') IS DISTINCT FROM 'platform'
     OR (r->'account'->'storeId') <> 'null'::jsonb THEN
    RAISE EXCEPTION 'Platform earn failed: %', r;
  END IF;

  r := promotions.earn_loyalty_points(
    '00000000-0000-4000-8000-000000940001'::uuid,
    'platform', NULL, 940001, 100, 'platform', NULL
  );
  IF (r->>'replayed')::boolean IS DISTINCT FROM true
     OR (r->'account'->>'pointsBalance')::bigint IS DISTINCT FROM 100 THEN
    RAISE EXCEPTION 'Platform earn replay failed: %', r;
  END IF;

  -- 2. Conflicting replay with same request_id must fail.
  failed := false;
  BEGIN
    PERFORM promotions.earn_loyalty_points(
      '00000000-0000-4000-8000-000000940001'::uuid,
      'platform', NULL, 940001, 50, 'platform', NULL
    );
  EXCEPTION WHEN SQLSTATE '40001' THEN
    failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Expected request_id conflict on earn'; END IF;

  -- 3. Store scope must remain completely separate from platform scope.
  r := promotions.earn_loyalty_points(
    '00000000-0000-4000-8000-000000940002'::uuid,
    'store', 940010, 940001, 40, 'store', NULL
  );
  IF (r->'account'->>'pointsBalance')::bigint IS DISTINCT FROM 40 THEN
    RAISE EXCEPTION 'Store earn failed: %', r;
  END IF;

  acct := promotions.read_loyalty_account(customer_subject, 'platform', NULL, NULL);
  IF (acct->>'pointsBalance')::bigint IS DISTINCT FROM 100 THEN
    RAISE EXCEPTION 'Platform balance contaminated by store earn: %', acct;
  END IF;

  BEGIN
    PERFORM promotions.read_loyalty_account(other_subject, 'platform', NULL, 940001);
    RAISE EXCEPTION 'expected an ownership denial for explicit account selection';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM promotions.read_loyalty_account(other_subject, 'platform', NULL, NULL);
    RAISE EXCEPTION 'expected a missing account for the second identity';
  EXCEPTION WHEN no_data_found THEN NULL;
  END;
  BEGIN
    PERFORM promotions.redeem_loyalty_points(other_subject,
      '00000000-0000-4000-8000-000000940095', 'platform', NULL, 940002, 1, 'platform', 940101);
    RAISE EXCEPTION 'expected an ownership denial for a different customer order';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM promotions.redeem_loyalty_points(customer_subject,
      '00000000-0000-4000-8000-000000940096', 'store', 940011, 940001, 1, 'store', 940101);
    RAISE EXCEPTION 'expected an ownership denial for a different Store program';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  IF has_function_privilege('scope_runtime',
      'promotions.apply_loyalty_redemption(uuid,text,bigint,bigint,bigint,text,bigint)', 'EXECUTE') THEN
    RAISE EXCEPTION 'runtime role can bypass redemption authorization';
  END IF;

  IF (promotions.read_operator_loyalty_account(
      '00000000-0000-4000-8000-000000940093', 'platform', NULL, 940001)->>'pointsBalance')::bigint <> 100 THEN
    RAISE EXCEPTION 'Operator account read failed';
  END IF;
  BEGIN
    PERFORM promotions.read_operator_loyalty_account(customer_subject, 'platform', NULL, 940001);
    RAISE EXCEPTION 'Expected customer denial for Operator account read';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  UPDATE operators.operators SET state = 'suspended' WHERE person_id = 940003;
  BEGIN
    PERFORM promotions.read_operator_loyalty_account(
      '00000000-0000-4000-8000-000000940093', 'platform', NULL, 940001);
    RAISE EXCEPTION 'Expected revoked Operator denial';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  -- 4. Reject invalid scope/store combinations.
  failed := false;
  BEGIN
    PERFORM promotions.earn_loyalty_points(
      '00000000-0000-4000-8000-000000940003'::uuid,
      'platform', 940010, 940001, 10, 'platform', NULL
    );
  EXCEPTION WHEN SQLSTATE '22023' THEN
    failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Expected invalid scope error for platform with store_id'; END IF;

  failed := false;
  BEGIN
    PERFORM promotions.earn_loyalty_points(
      '00000000-0000-4000-8000-000000940004'::uuid,
      'store', NULL, 940001, 10, 'store', NULL
    );
  EXCEPTION WHEN SQLSTATE '22023' THEN
    failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Expected invalid scope error for store without store_id'; END IF;

  -- 5. Redeem with replay and insufficient-balance rejection.
  r := promotions.redeem_loyalty_points(
    customer_subject,
    '00000000-0000-4000-8000-000000940005'::uuid,
    'platform', NULL, 940001, 60, 'platform', 940101
  );
  IF (r->'account'->>'pointsBalance')::bigint IS DISTINCT FROM 40
     OR (r->'entry'->>'pointsDelta')::bigint IS DISTINCT FROM -60 THEN
    RAISE EXCEPTION 'Redeem failed: %', r;
  END IF;

  r := promotions.redeem_loyalty_points(
    customer_subject,
    '00000000-0000-4000-8000-000000940005'::uuid,
    'platform', NULL, 940001, 60, 'platform', 940101
  );
  IF (r->>'replayed')::boolean IS DISTINCT FROM true
     OR (r->'account'->>'pointsBalance')::bigint IS DISTINCT FROM 40 THEN
    RAISE EXCEPTION 'Redeem replay failed: %', r;
  END IF;

  failed := false;
  BEGIN
    PERFORM promotions.redeem_loyalty_points(
    customer_subject,
      '00000000-0000-4000-8000-000000940006'::uuid,
      'platform', NULL, 940001, 41, 'platform', 940101
    );
  EXCEPTION WHEN SQLSTATE '40001' THEN
    failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Expected insufficient balance rejection on redeem'; END IF;

  -- 6. Reverse with replay and negative balance rejection.
  r := promotions.reverse_loyalty_points(
    '00000000-0000-4000-8000-000000940007'::uuid,
    'platform', NULL, 940001, -15, 'shared', 940101
  );
  IF (r->'account'->>'pointsBalance')::bigint IS DISTINCT FROM 25 THEN
    RAISE EXCEPTION 'Reverse failed: %', r;
  END IF;

  r := promotions.reverse_loyalty_points(
    '00000000-0000-4000-8000-000000940007'::uuid,
    'platform', NULL, 940001, -15, 'shared', 940101
  );
  IF (r->>'replayed')::boolean IS DISTINCT FROM true
     OR (r->'account'->>'pointsBalance')::bigint IS DISTINCT FROM 25 THEN
    RAISE EXCEPTION 'Reverse replay failed: %', r;
  END IF;

  failed := false;
  BEGIN
    PERFORM promotions.reverse_loyalty_points(
      '00000000-0000-4000-8000-000000940008'::uuid,
      'platform', NULL, 940001, -26, 'shared', 940101
    );
  EXCEPTION WHEN SQLSTATE '40001' THEN
    failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Expected negative balance rejection on reverse'; END IF;

  -- 7. Campaign budget fencing: reserve, replay, overrun rejection, funding mismatch, release.
  r := promotions.reserve_campaign_budget(
    '00000000-0000-4000-8000-000000940011'::uuid,
    'verify-budget-2026', 940101, 700, 'platform'
  );
  IF (r->'pool'->>'reservedMinor')::bigint IS DISTINCT FROM 700
     OR (r->>'replayed')::boolean IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Budget reserve failed: %', r;
  END IF;

  r := promotions.reserve_campaign_budget(
    '00000000-0000-4000-8000-000000940011'::uuid,
    'verify-budget-2026', 940101, 700, 'platform'
  );
  IF (r->>'replayed')::boolean IS DISTINCT FROM true
     OR (r->'pool'->>'reservedMinor')::bigint IS DISTINCT FROM 700 THEN
    RAISE EXCEPTION 'Budget reserve replay failed: %', r;
  END IF;

  failed := false;
  BEGIN
    PERFORM promotions.reserve_campaign_budget(
      '00000000-0000-4000-8000-000000940012'::uuid,
      'verify-budget-2026', 940102, 301, 'platform'
    );
  EXCEPTION WHEN SQLSTATE '40001' THEN
    failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Expected campaign budget overrun rejection'; END IF;

  failed := false;
  BEGIN
    PERFORM promotions.reserve_campaign_budget(
      '00000000-0000-4000-8000-000000940013'::uuid,
      'verify-budget-2026', 940102, 100, 'store'
    );
  EXCEPTION WHEN SQLSTATE '22023' THEN
    failed := true;
  END;
  IF NOT failed THEN RAISE EXCEPTION 'Expected funding party mismatch rejection'; END IF;

  r := promotions.release_campaign_budget(
    '00000000-0000-4000-8000-000000940014'::uuid,
    'verify-budget-2026', 940101, 200, 'platform'
  );
  IF (r->'pool'->>'reservedMinor')::bigint IS DISTINCT FROM 500 THEN
    RAISE EXCEPTION 'Budget release failed: %', r;
  END IF;

  failed := false;
  BEGIN
    PERFORM promotions.release_campaign_budget(
      '00000000-0000-4000-8000-000000940015'::uuid,
      'verify-budget-2026', 940101, 501, 'platform'
    );
  EXCEPTION WHEN SQLSTATE '40001' THEN
    failed := true;
    DELETE FROM identity.identity_links WHERE provider_subject = customer_subject;
  BEGIN
    PERFORM promotions.read_loyalty_account(customer_subject, 'platform', NULL, NULL);
    RAISE EXCEPTION 'expected a denial after identity unlink';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END;
  IF NOT failed THEN RAISE EXCEPTION 'Expected over-release rejection'; END IF;
END $$;

ROLLBACK;
