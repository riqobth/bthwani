-- +goose Up
-- Keep mixed_wallet_held strict for unsettled holds while allowing platform_cash_selected
-- to recognize verified mixed orders after settlement (order_settle / pickup_wallet_settle).
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.platform_cash_selected(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT EXISTS (
    SELECT FROM finance.order_tenders s JOIN commerce.orders o ON o.id=s.order_id
    JOIN finance.order_commission_terms t ON t.order_id=o.id
    JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
    WHERE s.order_id=target_order AND o.delivery_source='bthwani'
      AND o.handover_method='delivery' AND o.total_minor>0
      AND v.scope='synthetic_preview' AND v.currency=o.currency
      AND ((s.mode='cash' AND finance.agreement_allows_tender(v.payment_mode,'cash')) OR
           (s.mode='mixed' AND finance.agreement_allows_tender(v.payment_mode,'mixed')
            AND finance.mixed_wallet_hold_evidence(o.id)
            AND NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||o.id::text)))
  );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_cash_selected(target_order bigint) FROM PUBLIC;
