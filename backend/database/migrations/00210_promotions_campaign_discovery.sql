-- +goose Up
SET LOCAL check_function_bodies = off;

CREATE VIEW promotions.public_campaigns AS
 SELECT c.id,
    c.store_id,
    s.name AS store_name,
    c.title,
    k.code,
    k.discount_type,
    k.discount_value,
    k.currency,
    k.min_subtotal_minor,
    GREATEST(c.starts_at, k.starts_at) AS starts_at,
    LEAST(c.ends_at, k.expires_at) AS ends_at,
    (c.platform_opt_in AND c.featured AND (EXISTS ( SELECT
           FROM merchants.discoverable_stores m
          WHERE (m.id = c.store_id)))) AS marketplace
   FROM ((promotions.campaigns c
     JOIN merchants.published_stores s ON ((s.id = c.store_id)))
     JOIN promotions.coupons k ON (((k.id = c.coupon_id) AND (k.store_id = c.store_id))))
  WHERE (c.enabled AND (c.starts_at <= statement_timestamp()) AND (c.ends_at > statement_timestamp()) AND k.active AND ((k.starts_at IS NULL) OR (k.starts_at <= statement_timestamp())) AND ((k.expires_at IS NULL) OR (k.expires_at > statement_timestamp())) AND ((k.max_redemptions IS NULL) OR (k.redeemed_count < k.max_redemptions)));

-- +goose StatementBegin
CREATE FUNCTION promotions.featured_campaigns() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.store_name,
  'title',x.title,'code',x.code,'endsAt',x.ends_at) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns WHERE marketplace ORDER BY id DESC LIMIT 12) x;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.featured_campaigns() FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.featured_campaigns() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.public_campaign_detail(target_store bigint, target_campaign bigint, market boolean) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT promotions.public_campaign_json(c) FROM promotions.public_campaigns c
 WHERE c.store_id=target_store AND c.id=target_campaign AND (NOT market OR c.marketplace);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_campaign_detail(target_store bigint, target_campaign bigint, market boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_campaign_detail(target_store bigint, target_campaign bigint, market boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'storeId',c.store_id,'storeName',c.store_name,'title',c.title,
  'code',c.code,'discountType',c.discount_type,'discountValue',c.discount_value,'currency',c.currency,
  'minSubtotalMinor',c.min_subtotal_minor,'startsAt',c.starts_at,'endsAt',c.ends_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.public_campaign_page(before_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(promotions.public_campaign_json(x::promotions.public_campaigns) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns c WHERE c.marketplace
  AND (before_id IS NULL OR before_id=0 OR c.id<before_id) ORDER BY c.id DESC LIMIT 25) x;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_campaign_page(before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_campaign_page(before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.public_store_campaigns(target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'storeId',x.store_id,'storeName',x.store_name,
  'title',x.title,'code',x.code,'endsAt',x.ends_at) ORDER BY x.id DESC),'[]'::jsonb)
 FROM (SELECT * FROM promotions.public_campaigns WHERE store_id=target_store ORDER BY id DESC LIMIT 12) x;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.public_store_campaigns(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_store_campaigns(target_store bigint) TO scope_runtime;
