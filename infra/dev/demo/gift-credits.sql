-- Seed a deterministic synthetic gift credit for person_id=7101. Replays preserve state.
DO $$
DECLARE
  customer uuid;
  shop bigint;
  existing_payer bigint;
  created jsonb;
  seed_key uuid := '00000000-0000-4000-8000-00000000f001';
BEGIN
  SELECT provider_subject INTO STRICT customer
  FROM identity.identity_links
  WHERE person_id = 7101;

  SELECT store_id INTO STRICT shop
  FROM merchants.store_drafts
  WHERE original_name = 'مخبز التجربة';

  SELECT payer_person_id INTO existing_payer
  FROM finance.gift_credits
  WHERE request_id = seed_key;
  IF FOUND THEN
    IF existing_payer <> 7101 THEN
      RAISE EXCEPTION 'Conflicting synthetic gift credit seed';
    END IF;
    RETURN;
  END IF;

  created := finance.issue_gift_credit(
    customer,
    seed_key,
    NULL,
    false,
    250000,
    0,
    'YER',
    ARRAY[shop]
  );
  IF jsonb_typeof(created) IS DISTINCT FROM 'object' OR (created->>'id') IS NULL THEN
    RAISE EXCEPTION 'Synthetic gift credit seed failed: %', created;
  END IF;
END;
$$;
