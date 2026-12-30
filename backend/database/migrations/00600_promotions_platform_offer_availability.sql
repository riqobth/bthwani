-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.campaign_available(c promotions.campaigns,at_time timestamptz) RETURNS boolean
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT c.enabled AND c.starts_at<=at_time AND c.ends_at>at_time
  AND (c.budget_cap_minor IS NULL OR c.spent_minor<c.budget_cap_minor)
  AND EXISTS(SELECT FROM merchants.published_stores m WHERE m.id=c.store_id)
  AND EXISTS(SELECT FROM promotions.coupons k WHERE k.id=c.coupon_id AND k.store_id=c.store_id
   AND (k.funding_source='merchant' OR (finance.platform_offer_available(k.id,NULL) AND EXISTS(SELECT FROM merchants.store_availability a WHERE a.store_id=c.store_id AND a.pickup_enabled))) AND k.active AND (k.starts_at IS NULL OR k.starts_at<=at_time)
   AND (k.expires_at IS NULL OR k.expires_at>at_time)
   AND (k.max_redemptions IS NULL OR k.redeemed_count<k.max_redemptions));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_available(c promotions.campaigns,at_time timestamptz) FROM PUBLIC;
