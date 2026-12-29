-- +goose Up
-- Preserve the existing unadjusted-order checks. Adjusted orders have an
-- immutable original hold and a separate release, followed by effective settlement.
-- +goose StatementBegin
CREATE FUNCTION finance.adjusted_wallet_refund_candidate(target_order bigint,target_item bigint,partial boolean) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE
 o commerce.orders%ROWTYPE; i commerce.order_items%ROWTYPE; r commerce.refund_inspection_facts%ROWTYPE;
 e record; t finance.order_commission_terms%ROWTYPE; h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
 coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean; promo jsonb; return_snapshot jsonb; postings jsonb;
 lines jsonb; line_count bigint; gross numeric; offset_minor numeric; exact_lines boolean;
 customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
 merchant_key bigint; merchant_person bigint; original_fee bigint; fee bigint; net bigint; amount bigint; line_net bigint;
 version text;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO i FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=target_item;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO r FROM commerce.refund_inspection_facts WHERE order_id=target_order AND item_id=target_item;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO e FROM commerce.effective_order_economics WHERE order_id=target_order;
 IF o.status<>'completed' OR e.total_minor IS NULL OR e.total_minor<=0
  OR r.condition IS DISTINCT FROM 'apparently_intact' OR r.inspected_at IS NULL
  OR r.quantity<1 OR r.quantity>i.quantity OR (NOT partial AND r.quantity<>i.quantity)
  OR EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
  OR NOT finance.order_item_hold_evidence(target_order)
  OR NOT finance.order_item_adjustment_evidence(target_order)
  OR NOT promotions.order_item_adjustment_evidence(target_order)
  OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  OR NOT finance.has_verified_order_payment(target_order)
 THEN RETURN '409'::jsonb; END IF;

 SELECT count(*),coalesce(sum(line_total_minor::numeric),0),
  coalesce(sum(line_total_minor::numeric) FILTER(WHERE item_id<target_item),0),
  jsonb_agg(jsonb_build_array(item_id,unit_price_minor,quantity,line_total_minor) ORDER BY item_id),
  bool_and(unit_price_minor::numeric*quantity=line_total_minor)
 INTO line_count,gross,offset_minor,lines,exact_lines
 FROM commerce.effective_order_items WHERE order_id=target_order;
 IF exact_lines IS DISTINCT FROM true OR line_count<1 OR gross<=0 OR gross<>e.subtotal_minor
  OR gross-e.discount_minor<>e.total_minor OR i.line_total_minor<=0
  OR (NOT partial AND EXISTS(SELECT FROM commerce.effective_order_items
     WHERE order_id=target_order AND item_id<>target_item AND line_total_minor<>0))
 THEN RETURN '409'::jsonb; END IF;

 SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
 has_coupon:=FOUND;
 IF has_coupon THEN
  -- Validate the original captured terms and the effective adjustment independently.
  IF finance.return_captured_coupon_snapshot(target_order) IS NULL
   OR coupon.funding_source<>'merchant' OR coupon.released_at IS NOT NULL
  THEN RETURN '409'::jsonb; END IF;
  promo:=promotions.order_item_removal_economics(target_order,gross::bigint);
  IF promo IS NULL OR (promo->>'discountMinor')::bigint IS DISTINCT FROM e.discount_minor
  THEN RETURN '409'::jsonb; END IF;
 ELSIF e.discount_minor<>0 THEN RETURN '409'::jsonb;
 END IF;

 return_snapshot:=finance.return_evidence_snapshot(target_order,target_item);
 IF return_snapshot IS NULL OR NOT EXISTS(SELECT FROM finance.return_evidence_attestations a
   WHERE a.order_id=target_order AND a.item_id=target_item
    AND a.evidence_version=finance.return_evidence_version(return_snapshot) AND a.snapshot=return_snapshot)
 THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO t FROM finance.order_commission_terms WHERE order_id=target_order;
 IF NOT FOUND OR t.source<>'preview_agreement' OR NOT EXISTS(
  SELECT FROM finance.store_agreement_versions v JOIN finance.agreement_activations a ON a.version_id=v.id
  WHERE v.id=t.agreement_version_id AND v.scope='synthetic_preview' AND v.store_id=o.store_id
   AND v.currency=o.currency AND v.commission_bps=t.commission_bps AND v.payment_mode='wallet'
   AND v.collector='platform' AND v.rounding='truncate_minor' AND v.commission_basis='order_total'
   AND a.effective @> t.captured_at)
 THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
 IF NOT FOUND OR s.amount_minor<>e.total_minor OR s.settled_commission_bps IS DISTINCT FROM t.commission_bps
  OR NOT finance.order_settlement_postings_evidence(target_order)
  OR EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text)
 THEN RETURN '409'::jsonb; END IF;

 SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer'
  AND owner_id=o.customer_person_id AND account_kind='available' AND currency=o.currency;
 SELECT id INTO escrow_acc FROM finance.accounts WHERE owner_type='platform'
  AND owner_id=0 AND account_kind='escrow' AND currency=o.currency;
 original_fee:=trunc(e.total_minor::numeric*t.commission_bps::numeric/10000)::bigint;
 SELECT a.id,a.owner_id INTO merchant_acc,merchant_key FROM finance.postings p
  JOIN finance.accounts a ON a.id=p.account_id
  WHERE p.entry_id=s.id AND p.amount_minor=e.total_minor-original_fee
   AND a.owner_type='merchant' AND a.account_kind='available' AND a.currency=o.currency;
 SELECT person_id INTO merchant_person FROM merchants.merchants WHERE id=merchant_key;
 IF original_fee>0 THEN
  SELECT id INTO revenue_acc FROM finance.accounts WHERE owner_type='platform'
   AND owner_id=0 AND account_kind='revenue' AND currency=o.currency;
 END IF;
 IF customer_acc IS NULL OR escrow_acc IS NULL OR merchant_acc IS NULL OR merchant_person IS NULL
  OR (original_fee>0 AND revenue_acc IS NULL)
  OR NOT EXISTS(SELECT FROM merchants.store_owners so WHERE so.store_id=o.store_id AND so.merchant_id=merchant_key)
 THEN RETURN '409'::jsonb; END IF;

 -- Allocate net payment and settled commission over the effective lines using
 -- the same cumulative boundaries as the unadjusted partial-return policy.
 line_net:=(div(e.total_minor::numeric*(offset_minor+i.line_total_minor),gross)
            -div(e.total_minor::numeric*offset_minor,gross))::bigint;
 offset_minor:=div(e.total_minor::numeric*offset_minor,gross);
 IF partial THEN
  amount:=div(line_net::numeric*r.quantity,i.quantity)::bigint;
 ELSE
  amount:=e.total_minor; offset_minor:=0;
 END IF;
 fee:=(div(original_fee::numeric*(offset_minor+amount),e.total_minor::numeric)
       -div(original_fee::numeric*offset_minor,e.total_minor::numeric))::bigint;
 net:=amount-fee;
 IF amount<=0 OR net<0 OR fee<0 OR fee>amount
  OR (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=customer_acc)>9007199254740991
  OR (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)<net
  OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=revenue_acc)<fee)
 THEN RETURN '409'::jsonb; END IF;
 SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,a.owner_type,a.owner_id,a.account_kind,a.currency)
  ORDER BY p.entry_id,p.account_id) INTO postings
 FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
 WHERE p.entry_id IN(h.id,s.id) OR p.entry_id IN (
  SELECT a.release_entry_id FROM finance.order_item_adjustments a WHERE a.order_id=target_order);
 version:=finance.return_evidence_version(jsonb_build_object('return',return_snapshot,'terms',to_jsonb(t),
  'hold',to_jsonb(h),'settlement',to_jsonb(s),'postings',postings,'lines',lines,
  'economics',to_jsonb(e),'merchantId',merchant_key,'merchantPerson',merchant_person,
  'customerPerson',o.customer_person_id)
  || CASE WHEN has_coupon THEN jsonb_build_object('coupon',to_jsonb(coupon)) ELSE '{}'::jsonb END);
 RETURN jsonb_build_object('status','eligible','orderId',o.id,'itemId',i.item_id,'currency',o.currency,
  'soldQuantity',i.quantity,'returnedQuantity',r.quantity,'amountMinor',amount,'walletMinor',amount,
  'cashMinor',0,'merchantMinor',net,'platformMinor',fee,'holdEntryId',h.id,'settlementEntryId',s.id,
  'evidenceVersion',version,'customerAccount',customer_acc,'merchantAccount',merchant_acc,
  'revenueAccount',revenue_acc,'merchantNet',net,'fee',fee,
  'customerPerson',o.customer_person_id,'merchantPerson',merchant_person);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.adjusted_wallet_refund_candidate(target_order bigint,target_item bigint,partial boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
  THEN finance.adjusted_wallet_refund_candidate(target_order,target_item,false)
  ELSE finance.unadjusted_inspected_wallet_refund_candidate(target_order,target_item) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint,target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
  THEN finance.adjusted_wallet_refund_candidate(target_order,target_item,true)
  ELSE finance.unadjusted_partial_inspected_wallet_refund_candidate(target_order,target_item) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) FROM PUBLIC;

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
    mixed boolean; cash_only boolean; mixed_evidence jsonb; cash_evidence jsonb;
BEGIN
    physical:=commerce.return_inspection_evidence(target_order,target_item);
    IF physical IS NULL THEN RETURN NULL; END IF;
    -- A wallet hold is immutable. Its separately recorded releases explain the
    -- effective settlement amount and must be part of the attested evidence.
    IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p
      JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
      WHERE p.order_id=target_order)
      AND (SELECT mode FROM finance.effective_order_tender(target_order))='wallet' THEN
      IF NOT EXISTS(SELECT FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=target_item)
      THEN RETURN NULL; END IF;
      SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
      SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
      SELECT total_minor INTO total FROM commerce.effective_order_economics WHERE order_id=target_order;
      detail:=physical->'detail';
      detail:=detail||jsonb_build_object('orderTotalMinor',total,'paymentState',CASE
          WHEN s.id IS NOT NULL AND finance.has_verified_order_payment(target_order) THEN 'settled'
          WHEN s.id IS NULL AND finance.order_item_held_minor(target_order)=total THEN 'held'
          ELSE 'evidence_conflict' END,
        'holdEntryId',h.id,'releaseEntryId',NULL,'settlementEntryId',s.id);
      RETURN jsonb_build_object('detail',detail,'hold',to_jsonb(h),'settlement',to_jsonb(s),
        'originalOrderTotalMinor',physical#>'{detail,orderTotalMinor}',
        'effectiveEconomics',(SELECT to_jsonb(e) FROM commerce.effective_order_economics e WHERE e.order_id=target_order),
        'itemAdjustments',(SELECT jsonb_agg(jsonb_build_object('proposal',to_jsonb(p),'decision',to_jsonb(d),
          'finance',to_jsonb(a)) ORDER BY d.result_revision)
          FROM commerce.order_item_removal_proposals p JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id
          JOIN finance.order_item_adjustments a ON a.proposal_id=p.id WHERE p.order_id=target_order AND d.accepted),
        'postings',(SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,
          a.owner_type,a.owner_id,a.account_kind,a.currency) ORDER BY p.entry_id,p.account_id)
          FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
          WHERE p.entry_id IN(h.id,s.id) OR p.entry_id IN
            (SELECT release_entry_id FROM finance.order_item_adjustments WHERE order_id=target_order)))
        ||coalesce(finance.return_captured_coupon_snapshot(target_order)-'projection','{}'::jsonb)
        ||(physical-'detail');
    END IF;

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
CREATE OR REPLACE FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE page jsonb; detail jsonb; coupon jsonb; items jsonb:='[]'::jsonb;
 target bigint; effective record; lines jsonb; projection jsonb;
BEGIN
    page:=finance.read_return_payment_evidence_page(subject,before_order,before_item,include_attestation);
    IF jsonb_typeof(page) IS DISTINCT FROM 'object' THEN RETURN page; END IF;
    FOR detail IN SELECT value FROM jsonb_array_elements(page->'items') LOOP
        target:=(detail->>'orderId')::bigint;
        coupon:=finance.return_captured_coupon_snapshot(target);
        IF coupon IS NOT NULL THEN
            projection:=coupon->'projection';
            IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p
              JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target)
            THEN
              IF NOT promotions.order_item_adjustment_evidence(target) THEN
                RAISE EXCEPTION 'Invalid effective coupon evidence' USING ERRCODE='23514';
              END IF;
              SELECT * INTO effective FROM commerce.effective_order_economics WHERE order_id=target;
              SELECT jsonb_agg(jsonb_build_object('itemId',item_id,'title',title,'unit',unit,
                'unitPriceMinor',unit_price_minor,'quantity',quantity,'lineTotalMinor',line_total_minor) ORDER BY item_id)
              INTO lines FROM commerce.effective_order_items WHERE order_id=target;
              projection:=projection||jsonb_build_object('subtotalMinor',effective.subtotal_minor,
                'discountMinor',effective.discount_minor,'finalTotalMinor',effective.total_minor,
                'lineCount',jsonb_array_length(lines),'lines',lines);
            END IF;
            detail:=detail||jsonb_build_object('coupon',projection);
        END IF;
        items:=items||jsonb_build_array(detail);
    END LOOP;
    RETURN jsonb_build_object('items',items,'more',page->'more','couponEvidenceIncluded',true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) FROM PUBLIC;
