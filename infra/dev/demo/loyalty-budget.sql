-- Prepare a funded campaign budget pool for local verification. Replays are idempotent.
DO $$
DECLARE
  pool_row promotions.campaign_budget_pools;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM identity.people WHERE id = 7101) THEN
    RAISE EXCEPTION 'Missing synthetic customer person_id=7101';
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
