-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) RETURNS text
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN curr IS NULL OR curr !~ '^[A-Z]{3}$' OR NOT EXISTS (
   SELECT FROM merchants.published_stores WHERE id=target_store) THEN NULL
 ELSE coalesce((SELECT CASE WHEN v.collector='store' AND a.payment_mode='cash' THEN 'pickup_cash'
   ELSE a.payment_mode END FROM finance.checkout_agreement_at(target_store,curr,statement_timestamp()) a
   LEFT JOIN finance.store_agreement_versions v ON v.id=a.version_id),'agreement_gap') END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) TO scope_runtime;
