-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.capture_preview_order_terms(target_order bigint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION finance.capture_preview_order_terms(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
    SELECT CASE
      WHEN curr IS NULL OR curr !~ '^[A-Z]{3}$' OR NOT EXISTS (
        SELECT FROM merchants.published_stores WHERE id=target_store
      ) THEN NULL
      ELSE coalesce((SELECT payment_mode FROM finance.checkout_agreement_at(
        target_store,curr,statement_timestamp()
      )),'agreement_gap')
    END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
    ) AND EXISTS (SELECT FROM merchants.published_stores WHERE id=target_store);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.order_payment_source(target_order bigint) RETURNS text
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    cash_handed_over boolean;
    platform_collected boolean;
    has_hold boolean;
BEGIN
    SELECT * INTO ord FROM commerce.orders WHERE id=target_order;
    IF NOT FOUND OR ord.total_minor<=0 THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:' || target_order::text)
    THEN RETURN NULL; END IF;

    IF EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=target_order) THEN
        IF NOT finance.mixed_wallet_held(target_order) THEN RETURN NULL; END IF;
        IF EXISTS (
          SELECT FROM finance.order_tender_splits s
          JOIN finance.cod_custody c ON c.order_id=s.order_id AND c.store_id=ord.store_id
            AND c.currency=s.currency AND c.amount_minor=s.cash_minor AND c.status='collected'
          JOIN finance.cod_reservations r ON r.order_id=c.order_id AND r.captain_person_id=c.captain_person_id
            AND r.currency=c.currency AND r.amount_minor=c.amount_minor AND r.state='collected'
          JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
            AND e.reference_id=c.order_id AND e.currency=c.currency AND e.amount_minor=c.amount_minor
          WHERE s.order_id=target_order AND finance.platform_cash_selected(target_order)
            AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
              WHERE p.entry_id=e.id AND p.amount_minor=s.cash_minor AND a.owner_type='platform'
                AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=s.currency)
            AND (SELECT coalesce(sum(p.amount_minor),0) FROM finance.postings p WHERE p.entry_id=e.id)=0
            AND NOT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
              WHERE p.entry_id=e.id AND NOT (
                a.currency=s.currency AND
                ((a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='clearing' AND p.amount_minor=s.cash_minor)
                 OR (a.owner_type='captain' AND a.owner_id=c.captain_person_id
                     AND a.account_kind IN ('available','earned') AND p.amount_minor<0))))
        ) THEN RETURN 'mixed'; END IF;
        RETURN NULL;
    END IF;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.journal_entries collected ON collected.id=c.collect_entry_id
          AND collected.reference_type='cod_collect' AND collected.reference_id=target_order
          AND collected.currency=ord.currency AND collected.amount_minor=ord.total_minor
        JOIN finance.journal_entries handed ON handed.id=c.handover_entry_id
          AND handed.reference_type='cod_handover' AND handed.reference_id=target_order
          AND handed.currency=ord.currency AND handed.amount_minor=ord.total_minor
        WHERE c.order_id=target_order AND c.store_id=ord.store_id
          AND c.status='handed_over' AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
    ) INTO cash_handed_over;

    SELECT EXISTS (
        SELECT FROM finance.cod_custody c
        JOIN finance.cod_reservations r ON r.order_id=c.order_id AND r.captain_person_id=c.captain_person_id
          AND r.state='collected' AND r.currency=c.currency AND r.amount_minor=c.amount_minor
        JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
          AND e.reference_id=c.order_id AND e.currency=c.currency AND e.amount_minor=c.amount_minor
        WHERE c.order_id=target_order AND c.store_id=ord.store_id AND c.status='collected'
          AND c.currency=ord.currency AND c.amount_minor=ord.total_minor
          AND finance.platform_cash_selected(target_order)
    ) INTO platform_collected;

    SELECT EXISTS (SELECT FROM finance.journal_entries
                   WHERE idempotency_key='order_hold:' || target_order::text) INTO has_hold;
    IF cash_handed_over OR platform_collected THEN
        IF has_hold THEN RETURN NULL; END IF;
        RETURN 'cash';
    END IF;
    IF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order)
       OR EXISTS (SELECT FROM finance.order_tenders WHERE order_id=target_order) THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:' || target_order::text
               AND reference_type='order_hold' AND reference_id=target_order
               AND currency=ord.currency AND amount_minor=ord.total_minor) THEN
        RETURN 'wallet';
    END IF;
    RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_payment_source(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s finance.order_tender_splits%ROWTYPE; state text;
BEGIN
  IF target_store IS NULL THEN
    IF NOT EXISTS (SELECT FROM commerce.customer_orders o WHERE o.provider_subject=subject AND o.id=target_order)
      AND NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators op
        ON op.person_id=l.person_id AND op.state='active' WHERE l.provider_subject=subject)
    THEN RETURN NULL; END IF;
  ELSE
    IF NOT EXISTS (SELECT FROM commerce.store_orders o WHERE o.provider_subject=subject
      AND o.id=target_order AND o.store_id=target_store) THEN RETURN NULL; END IF;
  END IF;
  SELECT * INTO s FROM finance.order_tender_splits WHERE order_id=target_order;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text) THEN
    IF NOT finance.mixed_wallet_release_evidence(target_order) OR EXISTS (
      SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text
    ) THEN RAISE EXCEPTION 'Invalid mixed release evidence' USING ERRCODE='23514'; END IF;
    state:='released';
  ELSIF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text) THEN
    IF NOT finance.has_verified_order_payment(target_order) THEN
      RAISE EXCEPTION 'Invalid mixed settlement evidence' USING ERRCODE='23514'; END IF;
    state:='settled';
  ELSIF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order) THEN
    IF finance.order_payment_source(target_order) IS DISTINCT FROM 'mixed' THEN
      RAISE EXCEPTION 'Invalid mixed cash evidence' USING ERRCODE='23514'; END IF;
    state:='cash_collected';
  ELSIF finance.mixed_wallet_held(target_order) THEN state:='wallet_held';
  ELSIF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text) THEN
    RAISE EXCEPTION 'Invalid mixed payment evidence' USING ERRCODE='23514';
  ELSE state:='unpaid'; END IF;
  RETURN jsonb_build_object('walletMinor',s.wallet_minor,'cashMinor',s.cash_minor,'currency',s.currency,'state',state);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.record_order_tender(target_order bigint, selected_mode text, wallet_minor bigint, cash_minor bigint, currency text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF selected_mode NOT IN ('cash','mixed') OR selected_mode IS NULL OR
      (selected_mode='cash' AND (wallet_minor IS NOT NULL OR cash_minor IS NOT NULL OR currency IS NOT NULL)) OR
      (selected_mode='mixed' AND (wallet_minor IS NULL OR wallet_minor<=0 OR cash_minor IS NULL OR cash_minor<=0 OR currency IS NULL))
    THEN RAISE EXCEPTION 'Invalid tender selection' USING ERRCODE='22023'; END IF;
    INSERT INTO finance.order_tenders(order_id,mode) VALUES(target_order,selected_mode);
    IF selected_mode='mixed' THEN
      INSERT INTO finance.order_tender_splits(order_id,wallet_minor,cash_minor,currency)
      VALUES(target_order,wallet_minor,cash_minor,currency);
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.record_order_tender(target_order bigint, selected_mode text, wallet_minor bigint, cash_minor bigint, currency text) FROM PUBLIC;
