-- +goose Up
-- Match the agreement capture rule when a scheduled currency has no active version.
-- NULL means the public checkout is unavailable, including an unpublished Store.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT CASE
      WHEN NOT EXISTS (SELECT FROM merchants.direct_stores WHERE id=target_store) THEN NULL
      WHEN EXISTS (
        SELECT FROM finance.agreement_activations a
        WHERE a.store_id=target_store AND a.currency=curr AND a.effective @> statement_timestamp()
      ) THEN (
        SELECT v.payment_mode='cash' FROM finance.agreement_activations a
        JOIN finance.store_agreement_versions v ON v.id=a.version_id
        WHERE a.store_id=target_store AND a.currency=curr AND a.effective @> statement_timestamp()
      )
      WHEN EXISTS (
        SELECT FROM finance.agreement_activations a WHERE a.store_id=target_store AND a.currency=curr
      ) THEN NULL
      ELSE false
    END;
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves the current eligibility rule.
