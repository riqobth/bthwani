-- +goose Up
-- Finance owns the evidence and the reversal of an uncollected order hold.
-- +goose StatementBegin
CREATE FUNCTION finance.cancellation_hold_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS (
   SELECT FROM commerce.orders o
   JOIN finance.order_payment_attempts a ON a.order_id=o.id
     AND a.customer_person_id=o.customer_person_id AND a.amount_minor=o.total_minor AND a.currency=o.currency
   JOIN finance.journal_entries h ON h.id=a.hold_entry_id
     AND h.idempotency_key='order_hold:'||o.id::text AND h.reference_type='order_hold' AND h.reference_id=o.id
   WHERE o.id=target_order AND a.order_revision<=o.revision
     AND CASE WHEN EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id)
       THEN finance.mixed_wallet_hold_evidence(o.id)
       ELSE finance.wallet_order_transfer_evidence(o.id,false) END
     AND NOT EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=o.id AND t.mode='cash')
     AND NOT EXISTS (SELECT FROM finance.journal_entries j WHERE j.reference_id=o.id
       AND j.reference_type='order_hold' AND j.id<>h.id)
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cancellation_hold_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.order_cancellation_effect(target_order bigint) RETURNS text
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND THEN RETURN 'review'; END IF;
 -- Any collection, settlement or previous release needs separate reconciliation.
 IF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=o.id)
   OR EXISTS (SELECT FROM finance.cod_reservations WHERE order_id=o.id AND state='collected')
   OR EXISTS (SELECT FROM finance.journal_entries WHERE
      idempotency_key IN ('order_release:'||o.id::text,'order_settle:'||o.id::text)
      OR (reference_id=o.id AND reference_type IN ('order_release','order_settle','cod_collect','cod_handover')))
 THEN RETURN 'review'; END IF;
 -- Validate the captured tender and its agreement before interpreting absence of a hold.
 IF NOT EXISTS (
     SELECT FROM finance.order_commission_terms c
     LEFT JOIN finance.store_agreement_versions v ON v.id=c.agreement_version_id
     WHERE c.order_id=o.id AND (
       (c.agreement_version_id IS NULL AND c.source IN ('preview_configured','preview_default')
         AND NOT EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=o.id))
       OR (v.id IS NOT NULL AND v.store_id=o.store_id AND v.currency=o.currency
         AND v.commission_bps=c.commission_bps AND v.payment_mode=coalesce(
           (SELECT t.mode FROM finance.order_tenders t WHERE t.order_id=o.id),'wallet'))))
   OR EXISTS (
     SELECT FROM finance.order_tenders t
     JOIN finance.order_commission_terms c ON c.order_id=t.order_id
     LEFT JOIN finance.store_agreement_versions v ON v.id=c.agreement_version_id
     LEFT JOIN finance.order_tender_splits s ON s.order_id=t.order_id
     WHERE t.order_id=o.id AND (v.id IS NULL OR v.currency<>o.currency OR v.payment_mode<>t.mode
       OR (t.mode='mixed' AND (s.order_id IS NULL OR s.currency<>o.currency
         OR s.wallet_minor::numeric+s.cash_minor<>o.total_minor))
       OR (t.mode='cash' AND s.order_id IS NOT NULL)))
   OR EXISTS (SELECT FROM finance.order_tender_splits s WHERE s.order_id=o.id
      AND NOT EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=o.id AND t.mode='mixed'))
 THEN RETURN 'review'; END IF;
 IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||o.id::text
       OR (reference_id=o.id AND reference_type='order_hold'))
 THEN
   IF finance.cancellation_hold_evidence(o.id) THEN RETURN 'held'; END IF;
   RETURN 'review';
 END IF;
 IF EXISTS (SELECT FROM finance.order_payment_attempts WHERE order_id=o.id) THEN RETURN 'review'; END IF;
 RETURN 'unpaid';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_cancellation_effect(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.release_cancellation_effect(subject uuid,target_order bigint) RETURNS text
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; effect text; released bigint; authorized boolean;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order FOR UPDATE;
 IF NOT FOUND OR o.status NOT IN ('cancelled','rejected') THEN
   RAISE EXCEPTION 'Cancellation state required' USING ERRCODE='23514';
 END IF;
 SELECT EXISTS (SELECT FROM identity.identity_links l WHERE l.provider_subject=subject AND
   (l.person_id=o.customer_person_id OR EXISTS (
     SELECT FROM merchants.store_owners so JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
     JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
     WHERE so.store_id=o.store_id AND m.person_id=l.person_id)
    OR EXISTS (SELECT FROM operators.operators op WHERE op.person_id=l.person_id AND op.state='active')))
 INTO authorized;
 IF NOT authorized THEN RAISE EXCEPTION 'Cancellation actor unauthorized' USING ERRCODE='42501'; END IF;
 -- Replays verify the original release instead of posting a second entry.
 IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||o.id::text) THEN
   IF finance.cancellation_hold_evidence(o.id)
      AND (CASE WHEN EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id)
        THEN finance.mixed_wallet_release_evidence(o.id)
        ELSE finance.wallet_order_transfer_evidence(o.id,true) END)
      AND NOT EXISTS (SELECT FROM finance.cod_custody WHERE order_id=o.id)
      AND NOT EXISTS (SELECT FROM finance.cod_reservations WHERE order_id=o.id AND state='collected')
      AND NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||o.id::text
        OR (reference_id=o.id AND reference_type IN ('order_settle','cod_collect','cod_handover')))
   THEN RETURN 'released'; END IF;
   RAISE EXCEPTION 'Invalid cancellation release evidence' USING ERRCODE='23514';
 END IF;
 effect:=finance.order_cancellation_effect(o.id);
 IF effect='unpaid' THEN RETURN 'unpaid'; END IF;
 IF effect<>'held' THEN RETURN 'review'; END IF;
 released:=finance.release_order_hold(subject,o.id);
 IF released IS NULL OR released<=0 OR NOT (CASE
   WHEN EXISTS (SELECT FROM finance.order_tender_splits WHERE order_id=o.id)
     THEN finance.mixed_wallet_release_evidence(o.id)
   ELSE finance.wallet_order_transfer_evidence(o.id,true) END)
 THEN RAISE EXCEPTION 'Cancellation hold release failed' USING ERRCODE='23514'; END IF;
 RETURN 'released';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.release_cancellation_effect(subject uuid,target_order bigint) FROM PUBLIC;
