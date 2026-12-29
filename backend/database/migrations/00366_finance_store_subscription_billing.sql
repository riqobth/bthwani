-- +goose Up
-- Store owners may read their own subscription billing without internal review notes.
-- +goose StatementBegin
CREATE FUNCTION finance.store_subscription_billing(subject uuid, target_store bigint, before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF target_store IS NULL OR target_store<1 OR (before_id IS NOT NULL AND before_id<1) THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(
  SELECT FROM merchants.store_owners o
  JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
  JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
  JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
  WHERE o.store_id=target_store
 ) THEN RETURN '403'::jsonb; END IF;
 RETURN coalesce((
  SELECT jsonb_agg(jsonb_build_object(
   'id',s.id,'storeId',s.subscriber_id,'planLabel',s.plan_label,'currency',s.currency,'priceMinor',s.price_minor,
   'entitlementState',s.entitlement_state,
   'entitlementActive',s.entitlement_state='active' OR
      (s.entitlement_state='grace_period' AND clock_timestamp()<s.grace_ends_at),
   'gracePeriodDays',s.grace_period_days,'graceEndsAt',s.grace_ends_at,'currentPeriodEnd',s.current_period_end,
   'invoice',CASE WHEN i.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id',i.id,'amountMinor',i.amount_minor,'currency',i.currency,'state',i.invoice_state,'dueAt',i.due_at) END
  ) ORDER BY s.id DESC)
  FROM (
   SELECT * FROM finance.service_subscriptions WHERE subscriber_kind='store' AND subscriber_id=target_store
    AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 30
  ) s
  LEFT JOIN LATERAL (SELECT * FROM finance.subscription_invoices WHERE subscription_id=s.id ORDER BY id DESC LIMIT 1) i ON true
 ),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.store_subscription_billing(subject uuid, target_store bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.store_subscription_billing(subject uuid, target_store bigint, before_id bigint) TO scope_runtime;
