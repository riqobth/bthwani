-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION finance.platform_offer_state(subject uuid,target_store bigint,operator_view boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; rows jsonb;
BEGIN
 IF operator_view THEN actor:=finance.platform_offer_operator(subject);
 ELSE actor:=finance.platform_offer_owner(subject,target_store); END IF;
 IF actor IS NULL OR NOT EXISTS(SELECT FROM merchants.stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(x.item ORDER BY x.created_at DESC,x.id DESC),'[]'::jsonb) INTO rows
 FROM (
  SELECT v.id,v.created_at,jsonb_build_object(
   'versionId',v.id,'code',k.code,'title',k.title,'discountType',k.discount_type,
   'discountValue',k.discount_value,'currency',v.currency,'minSubtotalMinor',k.min_subtotal_minor,
   'budgetMinor',v.budget_minor,'spentMinor',c.spent_minor,'startsAt',c.starts_at,'endsAt',c.ends_at,
   'state',CASE WHEN r.version_id IS NOT NULL THEN 'revoked'
    WHEN a.version_id IS NOT NULL AND NOT finance.platform_offer_available(v.coupon_id,v.currency) THEN 'owner_changed'
    WHEN a.version_id IS NOT NULL THEN 'active'
    WHEN s.version_id IS NOT NULL AND s.generation<>finance.store_ownership_generation(v.store_id) THEN 'owner_changed'
    WHEN s.version_id IS NOT NULL THEN 'consented' ELSE 'proposed' END) AS item
  FROM finance.platform_offer_versions v JOIN promotions.coupons k ON k.id=v.coupon_id
  JOIN promotions.campaigns c ON c.id=v.campaign_id
  LEFT JOIN finance.platform_offer_consents s ON s.version_id=v.id
  LEFT JOIN finance.platform_offer_activations a ON a.version_id=v.id
  LEFT JOIN finance.platform_offer_revocations r ON r.version_id=v.id
  WHERE v.store_id=target_store ORDER BY v.created_at DESC,v.id DESC LIMIT 50
 ) x;
 RETURN jsonb_build_object('storeId',target_store,'versions',rows);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_offer_state(subject uuid,target_store bigint,operator_view boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.platform_offer_state(subject uuid,target_store bigint,operator_view boolean) TO scope_runtime;
