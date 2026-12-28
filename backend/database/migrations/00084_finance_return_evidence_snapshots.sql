-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.return_captured_coupon_snapshot(target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $_$
DECLARE
    o commerce.orders%ROWTYPE; coupon promotions.order_redemptions%ROWTYPE;
    n bigint; gross numeric; exact_lines boolean; lines jsonb; expected_discount bigint;
BEGIN
    SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO o FROM commerce.orders WHERE id=target_order;
    IF NOT FOUND THEN RAISE EXCEPTION 'Invalid captured coupon evidence' USING ERRCODE='23514'; END IF;
    SELECT count(*),sum(line_total_minor::numeric),
        bool_and(unit_price_minor::numeric*quantity=line_total_minor),
        jsonb_agg(jsonb_build_object('itemId',item_id,'title',title,'unit',unit,
          'unitPriceMinor',unit_price_minor,'quantity',quantity,'lineTotalMinor',line_total_minor) ORDER BY item_id)
    INTO n,gross,exact_lines,lines FROM commerce.order_items WHERE order_id=o.id;
    expected_discount:=CASE
      WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
      WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
        THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
      ELSE NULL END;
    IF n<1 OR n>50 OR exact_lines IS DISTINCT FROM true
      OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
      OR coupon.funding_source IS DISTINCT FROM 'merchant' OR coupon.released_at IS NOT NULL
      OR NOT EXISTS (SELECT FROM promotions.coupons c WHERE c.id=coupon.coupon_id
            AND c.store_id=o.store_id AND c.code=coupon.code)
      OR coupon.code !~ '^[A-Z0-9_-]{3,32}$'
      OR coupon.subtotal_minor NOT BETWEEN 0 AND 9007199254740991
      OR coupon.discount_value NOT BETWEEN 1 AND 9007199254740991
      OR coupon.subtotal_minor::numeric IS DISTINCT FROM gross
      OR coupon.final_total_minor IS DISTINCT FROM o.total_minor
      OR coupon.discount_minor IS DISTINCT FROM expected_discount
      OR coupon.discount_minor::numeric IS DISTINCT FROM gross-o.total_minor
    THEN RAISE EXCEPTION 'Invalid captured coupon evidence' USING ERRCODE='23514'; END IF;
    RETURN jsonb_build_object('coupon',to_jsonb(coupon),'lines',lines,'projection',jsonb_build_object(
      'orderId',o.id,'storeId',o.store_id,'couponId',coupon.coupon_id,
      'code',coupon.code,'title',coupon.title,'redeemedAt',coupon.redeemed_at,'fundingSource',coupon.funding_source,'currency',coupon.currency,
      'discountType',coupon.discount_type,'discountValue',coupon.discount_value,
      'subtotalMinor',coupon.subtotal_minor,'discountMinor',coupon.discount_minor,
      'finalTotalMinor',coupon.final_total_minor,'lineCount',n,'lines',lines));
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.return_captured_coupon_snapshot(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_attestation(target_order bigint, target_item bigint, current_version text) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
    SELECT jsonb_build_object('version',current_version,
        'state',CASE WHEN count(*) FILTER (WHERE a.evidence_version=current_version)>0 THEN 'recorded'
                     WHEN count(*)>0 THEN 'changed' ELSE 'pending' END,
        'recordedAt',max(a.attested_at) FILTER (WHERE a.evidence_version=current_version))
    FROM finance.return_evidence_attestations a WHERE a.order_id=target_order AND a.item_id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.return_evidence_attestation(target_order bigint, target_item bigint, current_version text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_snapshot(target_order bigint, target_item bigint) RETURNS jsonb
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
    mixed boolean; cash_only boolean; mixed_evidence jsonb; cash_evidence jsonb;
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
    SELECT NOT mixed AND (EXISTS(SELECT FROM finance.order_tenders WHERE order_id=target_order AND mode='cash')
      OR coalesce(finance.order_payment_source(target_order)='cash',false)) INTO cash_only;
    IF cash_only THEN
      SELECT jsonb_build_object('custody',to_jsonb(c),
        'reservation',(SELECT to_jsonb(r) FROM finance.cod_reservations r WHERE r.order_id=target_order),
        'terms',(SELECT to_jsonb(v) FROM finance.order_commission_terms v WHERE v.order_id=target_order),
        'postings',(SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,
          a.owner_type,a.owner_id,a.account_kind,a.currency) ORDER BY p.entry_id,p.account_id)
          FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
          WHERE p.entry_id IN (s.id,c.collect_entry_id,c.handover_entry_id)))
      INTO cash_evidence FROM finance.cod_custody c WHERE c.order_id=target_order;
    END IF;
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
        WHEN cash_only THEN CASE
          WHEN h.id IS NOT NULL OR x.id IS NOT NULL THEN 'evidence_conflict'
          WHEN total=0 AND s.id IS NULL AND cash_evidence IS NULL THEN 'not_required'
          WHEN s.id IS NOT NULL THEN CASE WHEN finance.has_verified_order_payment(target_order)
            THEN 'settled' ELSE 'evidence_conflict' END
          WHEN cash_evidence IS NOT NULL THEN CASE WHEN finance.cod_source_postings_evidence(target_order)
            THEN 'collected' ELSE 'evidence_conflict' END
          ELSE 'no_evidence' END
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
    IF cash_only AND total>0 THEN
      detail:=detail||jsonb_build_object('paymentAllocation',jsonb_build_object(
        'walletMinor',0,'cashMinor',total,'collectionEntryId',CASE
          WHEN finance.cod_source_postings_evidence(target_order)
          THEN (cash_evidence#>>'{custody,collect_entry_id}')::bigint END));
    END IF;
    RETURN jsonb_build_object('detail',detail,
      'hold',jsonb_build_array(h.id,h.reference_type,h.reference_id,h.currency,h.amount_minor),
      'release',jsonb_build_array(x.id,x.reference_type,x.reference_id,x.currency,x.amount_minor),
      'settlement',jsonb_build_array(s.id,s.reference_type,s.reference_id,s.currency,s.amount_minor))
      ||CASE WHEN cash_only THEN jsonb_build_object('cashPayment',cash_evidence) ELSE '{}'::jsonb END
      ||CASE WHEN mixed THEN jsonb_build_object('mixedPayment',mixed_evidence) ELSE '{}'::jsonb END
      ||coalesce(finance.return_captured_coupon_snapshot(target_order)-'projection','{}'::jsonb)
      ||(physical-'detail');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.return_evidence_snapshot(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_version(snapshot jsonb) RETURNS text
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT encode(sha256(convert_to(snapshot::text,'UTF8')),'hex');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.return_evidence_version(snapshot jsonb) FROM PUBLIC;
