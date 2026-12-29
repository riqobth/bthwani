-- +goose Up
-- The original coupon terms are retained. Amounts describe the accepted order revision.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.redemption_json(r promotions.order_redemptions) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('code',r.code,'title',r.title,'fundingSource',r.funding_source,
  'discountType',r.discount_type,'discountValue',r.discount_value,
  'subtotalMinor',coalesce(e.subtotal_minor,r.subtotal_minor),
  'discountMinor',coalesce(e.discount_minor,r.discount_minor),
  'finalTotalMinor',coalesce(e.total_minor,r.final_total_minor))
 FROM (SELECT 1) singleton
 LEFT JOIN commerce.effective_order_economics e ON e.order_id=r.order_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.redemption_json(r promotions.order_redemptions) FROM PUBLIC;
