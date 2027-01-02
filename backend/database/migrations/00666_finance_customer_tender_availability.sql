-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE finance.customer_checkout_payment_readiness(target_store,curr)
  WHEN 'cash' THEN true WHEN 'choice' THEN true WHEN 'wallet' THEN false ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) TO scope_runtime;
