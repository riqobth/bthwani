-- Prepare synthetic platform loyalty balance for Customer (7101)
-- and a funded campaign budget pool for local verification. Replays are idempotent.
DO $$
DECLARE
  earn_res jsonb;
  pool_row promotions.campaign_budget_pools;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM identity.people WHERE id = 7101) THEN
    RAISE EXCEPTION 'Missing synthetic customer person_id=7101';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM promotions.loyalty_entries
    WHERE request_id = '00000000-0000-4000-8000-00000000e101'::uuid
  ) THEN
    earn_res := promotions.earn_loyalty_points(
      '00000000-0000-4000-8000-00000000e101'::uuid,
      'platform',
      NULL,
      7101,
      250,
      'platform',
      NULL
    );
    IF (earn_res->'account'->>'programScope') IS DISTINCT FROM 'platform' THEN
      RAISE EXCEPTION 'Synthetic loyalty seed failed: %', earn_res;
    END IF;
  END IF;

  INSERT INTO promotions.campaign_budget_pools (
    campaign_key,
    funding_party,
    budget_limit_minor,
    reserved_minor,
    currency
  )
  VALUES ('demo-seasonal-2026', 'platform', 100000, 0, 'YER')
  ON CONFLICT (campaign_key) DO NOTHING;

  SELECT * INTO STRICT pool_row
  FROM promotions.campaign_budget_pools
  WHERE campaign_key = 'demo-seasonal-2026';

  IF pool_row.funding_party <> 'platform' OR pool_row.currency <> 'YER' THEN
    RAISE EXCEPTION 'Conflicting synthetic campaign budget pool demo-seasonal-2026';
  END IF;
END;
$$;
