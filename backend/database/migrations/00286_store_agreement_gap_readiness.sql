-- +goose Up
-- Resolve the same scheduled terms for checkout, capture and owner readiness.
-- +goose StatementBegin
CREATE FUNCTION finance.checkout_agreement_at(target_store bigint, curr text, at_time timestamptz)
RETURNS TABLE(version_id uuid, payment_mode text, scheduled boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT v.id, CASE WHEN v.id IS NOT NULL THEN v.payment_mode
                      WHEN s.scheduled THEN NULL ELSE 'wallet'::text END, s.scheduled
    FROM (SELECT EXISTS (
        SELECT FROM finance.agreement_activations a
        WHERE a.store_id=target_store AND a.currency=curr
    ) AS scheduled) s
    LEFT JOIN finance.agreement_activations a
      ON a.store_id=target_store AND a.currency=curr AND a.effective @> at_time
    LEFT JOIN finance.store_agreement_versions v ON v.id=a.version_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.checkout_agreement_at(bigint,text,timestamptz) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.capture_preview_order_terms(target_order bigint)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE captured timestamptz := clock_timestamp();
BEGIN
    INSERT INTO finance.order_commission_terms
        (order_id, commission_bps, source, captured_at, agreement_version_id)
    SELECT o.id, coalesce(v.commission_bps,sc.commission_bps,500),
           CASE WHEN v.id IS NOT NULL THEN 'preview_agreement'
                WHEN sc.store_id IS NOT NULL THEN 'preview_configured'
                ELSE 'preview_default' END,
           captured, v.id
    FROM commerce.orders o
    CROSS JOIN LATERAL finance.checkout_agreement_at(o.store_id,o.currency,captured) selected
    LEFT JOIN finance.store_agreement_versions v ON v.id=selected.version_id
    LEFT JOIN finance.store_commissions sc ON sc.store_id=o.store_id
    WHERE o.id=target_order AND selected.payment_mode IS NOT NULL;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No eligible agreement terms' USING ERRCODE='BT001';
    END IF;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT CASE
      WHEN curr IS NULL OR curr !~ '^[A-Z]{3}$' OR NOT EXISTS (
        SELECT FROM merchants.direct_stores WHERE id=target_store
      ) THEN NULL
      ELSE coalesce((SELECT payment_mode FROM finance.checkout_agreement_at(
        target_store,curr,statement_timestamp()
      )),'agreement_gap')
    END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_payment_readiness(bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.customer_checkout_payment_readiness(bigint,text) TO scope_runtime;

-- Keep the legacy public contract available for older clients.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT CASE finance.customer_checkout_payment_readiness(target_store,curr)
      WHEN 'cash' THEN true WHEN 'wallet' THEN false ELSE NULL END;
$$;
-- +goose StatementEnd

-- This projection reveals only the currencies whose published checkout is
-- blocked. Owner, active Merchant and current Store grant are checked together.
-- +goose StatementBegin
CREATE FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object(
      'storeId',target_store,
      'gapCurrencies',coalesce((
        SELECT jsonb_agg(s.currency ORDER BY s.currency COLLATE "C")
        FROM (
          SELECT DISTINCT a.currency FROM finance.agreement_activations a
          WHERE a.store_id=target_store
        ) s
        WHERE finance.customer_checkout_payment_readiness(target_store,s.currency)='agreement_gap'
      ),'[]'::jsonb)
    )
    WHERE EXISTS (
      SELECT FROM merchants.store_owners o
      JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
      JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
      JOIN identity.store_access_grants g ON g.person_id=m.person_id
        AND g.store_id=o.store_id AND g.revoked_at IS NULL
      WHERE o.store_id=target_store
    ) AND EXISTS (SELECT FROM merchants.direct_stores WHERE id=target_store);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_store_payment_readiness(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.merchant_store_payment_readiness(uuid,bigint) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves captured terms and agreement evidence.
