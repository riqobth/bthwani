-- +goose Up
-- Finance owns the evidence required to accept the captured payment method.
-- +goose StatementBegin
CREATE FUNCTION finance.order_acceptance_ready(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((
  SELECT CASE WHEN o.total_minor=0 THEN o.handover_method='pickup'
   WHEN EXISTS(SELECT FROM finance.order_tenders t WHERE t.order_id=o.id)
    THEN finance.platform_cash_selected(o.id)
   ELSE coalesce(v.payment_mode,'wallet')='wallet'
    AND finance.wallet_order_transfer_evidence(o.id,false)
   END
  FROM commerce.orders o JOIN finance.order_commission_terms t ON t.order_id=o.id
  LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
  WHERE o.id=target_order AND o.status='pending'
   AND NOT EXISTS(SELECT FROM finance.journal_entries e WHERE e.idempotency_key IN
     ('order_release:'||o.id::text,'order_settle:'||o.id::text))
 ),false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_acceptance_ready(target_order bigint) FROM PUBLIC;
