-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.captain_order_cash_due(subject uuid, target_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
  SELECT jsonb_build_object('amountMinor',coalesce(s.cash_minor,o.total_minor),'currency',o.currency)
  FROM fulfillment.captain_board b JOIN commerce.orders o ON o.id=b.order_id
  LEFT JOIN finance.order_tender_splits s ON s.order_id=o.id
  WHERE b.provider_subject=subject AND b.order_id=target_order
    AND finance.platform_cash_selected(o.id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.captain_order_cash_due(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_order_cash_due(subject uuid, target_order bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.cod_custody_json(rec finance.cod_custody) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'orderId',rec.order_id,'captainPersonId',rec.captain_person_id,'storeId',rec.store_id,
        'currency',rec.currency,'amountMinor',rec.amount_minor,'status',rec.status,
        'collectEntryId',rec.collect_entry_id,'collectedAt',rec.collected_at,
        'handoverEntryId',rec.handover_entry_id,'handedOverAt',rec.handed_over_at
    ) || CASE WHEN EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=rec.order_id)
              THEN jsonb_build_object('collectionMode','retain') ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cod_custody_json(rec finance.cod_custody) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE finance.customer_checkout_payment_readiness(target_store,curr)
      WHEN 'cash' THEN true WHEN 'wallet' THEN false ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_captain_cod_custody(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    balances_json jsonb;
    coverage_json jsonb;
    pending_json jsonb;
    records_json jsonb;
BEGIN
    SELECT c.person_id INTO actor
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject AND c.active = true
    FOR SHARE OF l, c;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'currency', a.currency,
            'balanceMinor', a.balance_minor
        ) ORDER BY a.currency
    ), '[]'::jsonb)
    INTO balances_json
    FROM finance.accounts a
    WHERE a.owner_type = 'captain'
      AND a.owner_id = actor
      AND a.account_kind = 'escrow'
      AND a.balance_minor > 0;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'currency', q.currency, 'availableMinor', q.balance - q.reserved,
        'reservedMinor', q.reserved
    ) ORDER BY q.currency), '[]'::jsonb) INTO coverage_json
    FROM (
        SELECT a.currency, sum(a.balance_minor) AS balance, sum(finance.cod_reserved_minor(a.id)) AS reserved
        FROM finance.accounts a WHERE a.owner_type='captain' AND a.owner_id=actor
          AND a.account_kind IN ('available','earned') GROUP BY a.currency
    ) q;

    SELECT coalesce(jsonb_agg(
        jsonb_build_object(
            'orderId', p.id,
            'storeId', p.store_id,
            'currency', p.currency,
            'totalMinor', p.total_minor
        ) ORDER BY p.id DESC
    ), '[]'::jsonb)
    INTO pending_json
    FROM (
        SELECT o.id, o.store_id, o.currency, coalesce(s.cash_minor,o.total_minor) AS total_minor
        FROM fulfillment.deliveries d
        JOIN commerce.orders o ON o.id = d.order_id
        LEFT JOIN finance.order_tender_splits s ON s.order_id=o.id
        WHERE d.captain_id = actor
          AND d.stage = 'delivered'
          AND (o.delivery_source IS DISTINCT FROM 'bthwani' OR
               (finance.platform_cash_selected(o.id) AND EXISTS (
                 SELECT FROM finance.cod_reservations r WHERE r.order_id=o.id
                 AND r.captain_person_id=actor AND r.state='reserved')))
          AND o.total_minor > 0
          AND (s.order_id IS NOT NULL OR NOT EXISTS (
              SELECT 1 FROM finance.journal_entries je
              WHERE je.reference_type = 'order_hold' AND je.reference_id = o.id
          ))
          AND NOT EXISTS (
              SELECT 1 FROM finance.cod_custody cc
              WHERE cc.order_id = o.id
          )
        ORDER BY o.id DESC
        LIMIT 100
    ) p;

    SELECT coalesce(jsonb_agg(
        finance.cod_custody_json(r) ORDER BY r.collected_at DESC, r.order_id DESC
    ), '[]'::jsonb)
    INTO records_json
    FROM (
        SELECT * FROM finance.cod_custody
        WHERE captain_person_id = actor
        ORDER BY collected_at DESC, order_id DESC
        LIMIT 100
    ) r;

    RETURN jsonb_build_object(
        'balances', balances_json,
        'coverage', coverage_json,
        'pendingOrders', pending_json,
        'records', records_json
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_captain_cod_custody(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_cod_custody(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_cod_custody(operator_subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    op_id bigint;
    records_json jsonb;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF l, o;
    IF NOT FOUND THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(
        finance.cod_custody_json(r)
        ORDER BY CASE WHEN r.status = 'collected' THEN 0 ELSE 1 END, r.collected_at DESC, r.order_id DESC
    ), '[]'::jsonb)
    INTO records_json
    FROM (
        SELECT * FROM finance.cod_custody
        ORDER BY CASE WHEN status = 'collected' THEN 0 ELSE 1 END, collected_at DESC, order_id DESC
        LIMIT 200
    ) r;

    RETURN records_json;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_cod_custody(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_cod_custody(operator_subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.platform_cash_selected(target_order bigint) RETURNS boolean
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
      AND ((s.mode='cash' AND v.payment_mode='cash') OR
           (s.mode='mixed' AND v.payment_mode='mixed' AND finance.mixed_wallet_held(o.id)))
  );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_cash_selected(target_order bigint) FROM PUBLIC;
