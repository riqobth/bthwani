-- +goose Up
-- Expose the separately recorded mixed payment shares for operator review.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.return_evidence_snapshot(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    physical jsonb;
    detail jsonb;
    total bigint;
    currency text;
    h finance.journal_entries%ROWTYPE;
    x finance.journal_entries%ROWTYPE;
    s finance.journal_entries%ROWTYPE;
    mixed boolean; mixed_evidence jsonb;
BEGIN
    physical:=commerce.return_inspection_evidence(target_order,target_item);
    IF physical IS NULL THEN RETURN NULL; END IF;
    detail:=physical->'detail';
    total:=(detail->>'orderTotalMinor')::bigint;
    currency:=detail->>'currency';
    SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
    SELECT * INTO x FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text;
    SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
    SELECT EXISTS(SELECT FROM finance.order_tender_splits WHERE order_id=target_order) INTO mixed;
    IF mixed THEN
      SELECT jsonb_build_object('split',to_jsonb(t),
        'custody',(SELECT to_jsonb(c) FROM finance.cod_custody c WHERE c.order_id=target_order),
        'reservation',(SELECT to_jsonb(r) FROM finance.cod_reservations r WHERE r.order_id=target_order),
        'terms',(SELECT to_jsonb(v) FROM finance.order_commission_terms v WHERE v.order_id=target_order),
        'postings',(SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,
          a.owner_type,a.owner_id,a.account_kind,a.currency) ORDER BY p.entry_id,p.account_id)
          FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
          WHERE p.entry_id IN (h.id,x.id,s.id) OR p.entry_id IN
            (SELECT collect_entry_id FROM finance.cod_custody WHERE order_id=target_order)))
      INTO mixed_evidence FROM finance.order_tender_splits t WHERE t.order_id=target_order;
    END IF;
    detail:=detail||jsonb_build_object(
      'paymentState',CASE
        WHEN mixed THEN CASE
          WHEN h.id IS NULL AND x.id IS NULL AND s.id IS NULL THEN 'no_evidence'
          WHEN NOT finance.mixed_wallet_hold_evidence(target_order) OR x.id IS NOT NULL AND s.id IS NOT NULL
            THEN 'evidence_conflict'
          WHEN x.id IS NOT NULL THEN CASE WHEN finance.mixed_wallet_release_evidence(target_order)
            THEN 'released' ELSE 'evidence_conflict' END
          WHEN s.id IS NOT NULL THEN CASE WHEN finance.has_verified_order_payment(target_order)
            THEN 'settled' ELSE 'evidence_conflict' END
          ELSE 'held' END
        WHEN h.id IS NOT NULL AND (h.reference_type<>'order_hold' OR h.reference_id<>target_order OR h.currency<>currency OR h.amount_minor<>total)
          OR x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>target_order OR x.currency<>currency OR x.amount_minor<>total)
          OR s.id IS NOT NULL AND (s.reference_type<>'order_settle' OR s.reference_id<>target_order OR s.currency<>currency OR s.amount_minor<>total)
          OR x.id IS NOT NULL AND s.id IS NOT NULL
          OR h.id IS NULL AND (x.id IS NOT NULL OR s.id IS NOT NULL)
          OR total=0 AND h.id IS NOT NULL THEN 'evidence_conflict'
        WHEN total=0 THEN 'not_required'
        WHEN x.id IS NOT NULL THEN 'released'
        WHEN s.id IS NOT NULL THEN 'settled'
        WHEN h.id IS NOT NULL THEN 'held'
        ELSE 'no_evidence' END,
      'holdEntryId',CASE WHEN h.reference_type='order_hold' AND h.reference_id=target_order THEN h.id END,
      'releaseEntryId',CASE WHEN x.reference_type='order_release' AND x.reference_id=target_order THEN x.id END,
      'settlementEntryId',CASE WHEN s.reference_type='order_settle' AND s.reference_id=target_order THEN s.id END);
    IF mixed THEN
      detail:=detail||jsonb_build_object('paymentAllocation',jsonb_build_object(
        'walletMinor',(mixed_evidence#>>'{split,wallet_minor}')::bigint,
        'cashMinor',(mixed_evidence#>>'{split,cash_minor}')::bigint,
        'collectionEntryId',CASE WHEN finance.cod_source_postings_evidence(target_order)
          THEN (mixed_evidence#>>'{custody,collect_entry_id}')::bigint END));
    END IF;
    RETURN jsonb_build_object('detail',detail,
      'hold',jsonb_build_array(h.id,h.reference_type,h.reference_id,h.currency,h.amount_minor),
      'release',jsonb_build_array(x.id,x.reference_type,x.reference_id,x.currency,x.amount_minor),
      'settlement',jsonb_build_array(s.id,s.reference_type,s.reference_id,s.currency,s.amount_minor))
      ||CASE WHEN mixed THEN jsonb_build_object('mixedPayment',mixed_evidence) ELSE '{}'::jsonb END
      ||coalesce(finance.return_captured_coupon_snapshot(target_order)-'projection','{}'::jsonb)
      ||(physical-'detail');
END;
$$;
-- +goose StatementEnd
