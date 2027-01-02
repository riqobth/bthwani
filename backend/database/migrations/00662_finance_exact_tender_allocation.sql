-- +goose Up
-- Allocate against the original payment shares using integer currency units.
-- A nonintegral or exhausted share requires Finance review.
-- +goose StatementBegin
CREATE FUNCTION finance.exact_tender_allocation(amount bigint, original_wallet bigint, original_cash bigint, remaining_wallet bigint, remaining_cash bigint) RETURNS jsonb
 LANGUAGE plpgsql IMMUTABLE STRICT SET search_path TO 'pg_catalog' AS $$
DECLARE original_total numeric; wallet_share numeric; cash_share numeric;
BEGIN
 IF amount<0 OR original_wallet<0 OR original_cash<0 OR remaining_wallet<0 OR remaining_cash<0
  OR remaining_wallet>original_wallet OR remaining_cash>original_cash THEN RETURN NULL; END IF;
 original_total:=original_wallet::numeric+original_cash;
 IF original_total<=0 OR original_total>9007199254740991 OR amount>original_total
  OR mod(amount::numeric*original_wallet,original_total)<>0 THEN RETURN NULL; END IF;
 wallet_share:=div(amount::numeric*original_wallet,original_total);
 cash_share:=amount-wallet_share;
 IF wallet_share>remaining_wallet OR cash_share>remaining_cash THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('walletMinor',wallet_share::bigint,'cashMinor',cash_share::bigint);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.exact_tender_allocation(amount bigint, original_wallet bigint, original_cash bigint, remaining_wallet bigint, remaining_cash bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.quote_order_item_removal(target_order bigint,item_ids bigint[]) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; e record; t record; p jsonb; r finance.cod_reservations%ROWTYPE;
 s numeric; exact_lines boolean; all_n bigint; matched bigint; total numeric; w numeric; c numeric; delta bigint;
 held boolean; h bigint; reservation jsonb; original_wallet bigint; original_cash bigint; allocation jsonb;
BEGIN
 -- Platform allocations are immutable until an adjustment can transfer their funding.
 IF EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=target_order) THEN RETURN NULL; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND OR o.status NOT IN ('accepted','ready') OR item_ids IS NULL OR cardinality(item_ids)=0
    OR item_ids IS DISTINCT FROM ARRAY(SELECT DISTINCT x FROM unnest(item_ids) x ORDER BY x)
    OR EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
 THEN RETURN NULL; END IF;
 SELECT * INTO e FROM commerce.effective_order_economics WHERE order_id=target_order;
 SELECT * INTO t FROM finance.effective_order_tender(target_order);
 IF e.total_minor IS NULL OR e.total_minor<=0 OR e.subtotal_minor::numeric-e.discount_minor<>e.total_minor
   OR t.wallet_minor IS NULL OR t.cash_minor IS NULL OR t.wallet_minor::numeric+t.cash_minor<>e.total_minor
   OR t.wallet_minor<0 OR t.cash_minor<0 OR t.mode NOT IN ('wallet','cash','mixed')
   OR NOT finance.order_item_adjustment_evidence(target_order)
   OR NOT promotions.order_item_adjustment_evidence(target_order)
   OR finance.order_cancellation_effect(target_order) NOT IN ('held','unpaid')
   OR EXISTS(SELECT FROM finance.cod_custody WHERE order_id=target_order)
   OR EXISTS(SELECT FROM finance.journal_entries WHERE reference_id=target_order
      AND reference_type IN ('order_release','order_settle','cod_collect','cod_handover'))
 THEN RETURN NULL; END IF;
 SELECT count(*),count(*) FILTER(WHERE item_id=ANY(item_ids)),
   coalesce(sum(line_total_minor::numeric) FILTER(WHERE NOT(item_id=ANY(item_ids))),0),
   bool_and(unit_price_minor::numeric*quantity=line_total_minor)
 INTO all_n,matched,s,exact_lines FROM commerce.effective_order_items WHERE order_id=target_order;
 -- Check the same canonical whole-line facts used at checkout.
 IF matched<>cardinality(item_ids) OR matched>=all_n OR NOT exact_lines OR s>9007199254740991
    OR (SELECT coalesce(sum(line_total_minor::numeric),0) FROM commerce.effective_order_items WHERE order_id=target_order)<>e.subtotal_minor
 THEN RETURN NULL; END IF;
 p:=promotions.order_item_removal_economics(target_order,s::bigint);
 IF p IS NULL THEN RETURN NULL; END IF;
 total:=s-(p->>'discountMinor')::numeric;
 IF total<=0 OR total>e.total_minor OR total>9007199254740991 THEN RETURN NULL; END IF;
 IF t.mode='mixed' THEN
  SELECT wallet_minor,cash_minor INTO original_wallet,original_cash FROM finance.order_tender_splits WHERE order_id=target_order;
  IF original_wallet IS NULL OR original_cash IS NULL OR original_wallet::numeric+original_cash<>o.total_minor
  THEN RETURN NULL; END IF;
  allocation:=finance.exact_tender_allocation(total::bigint,original_wallet,original_cash,t.wallet_minor,t.cash_minor);
  IF allocation IS NULL THEN RETURN NULL; END IF;
  w:=(allocation->>'walletMinor')::bigint; c:=(allocation->>'cashMinor')::bigint;
 ELSIF t.mode='wallet' THEN w:=total; c:=0;
 ELSE w:=0; c:=total; END IF;
 IF w>t.wallet_minor OR c>t.cash_minor THEN RETURN NULL; END IF;
 held:=EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text
       OR (reference_id=target_order AND reference_type='order_hold'));
 IF held THEN
  IF t.mode='cash' OR finance.order_item_held_minor(target_order) IS DISTINCT FROM t.wallet_minor THEN RETURN NULL; END IF;
  SELECT id INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
 ELSE
  IF EXISTS(SELECT FROM finance.order_payment_attempts WHERE order_id=target_order) THEN RETURN NULL; END IF;
 END IF;
 SELECT * INTO r FROM finance.cod_reservations WHERE order_id=target_order AND state='reserved';
 IF FOUND THEN
  IF r.amount_minor<>t.cash_minor OR r.currency<>o.currency OR NOT EXISTS(
    SELECT FROM finance.cod_source_allocations a WHERE a.order_id=target_order
      AND a.assignment_revision=r.assignment_revision AND a.funded_minor::numeric+a.earned_minor=r.amount_minor)
  THEN RETURN NULL; END IF;
  reservation:=to_jsonb(r);
 END IF;
 delta:=CASE WHEN held THEN t.wallet_minor-w::bigint ELSE 0 END;
 RETURN jsonb_build_object('newTotalMinor',total::bigint,'currentTotalMinor',e.total_minor,
  'subtotalMinor',s::bigint,'discountMinor',(p->>'discountMinor')::bigint,'currency',o.currency,
  'currentWalletMinor',t.wallet_minor,'newWalletMinor',w::bigint,'currentCashMinor',t.cash_minor,
  'newCashMinor',c::bigint,'walletReleaseMinor',delta,'tenderMode',t.mode,'holdEntryId',h,
  'itemIds',to_jsonb(item_ids),'currentRevision',o.revision,'promotion',p,'codReservation',reservation);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.quote_order_item_removal(target_order bigint,item_ids bigint[]) FROM PUBLIC;

-- This is a review projection only. It never authorizes or posts a refund.
-- Use the same cumulative line boundaries as inspected wallet refunds.
-- Adjusted orders and measured items require separate evidence.
-- +goose StatementBegin
CREATE FUNCTION finance.mixed_return_allocation_preview(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; i record; r commerce.refund_inspection_facts%ROWTYPE;
 s finance.order_tender_splits%ROWTYPE; gross numeric; preceding numeric; exact_lines boolean;
 amount numeric; line_net numeric; allocation jsonb;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND OR o.status<>'completed' OR o.total_minor<=0
  OR EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
  OR EXISTS(SELECT FROM commerce.order_item_removal_proposals p
    JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
  OR EXISTS(SELECT FROM finance.inspected_wallet_refunds WHERE order_id=target_order)
  OR NOT finance.has_verified_order_payment(target_order)
  OR NOT finance.mixed_wallet_hold_evidence(target_order)
  OR NOT finance.cod_source_postings_evidence(target_order)
 THEN RETURN NULL; END IF;
 SELECT * INTO s FROM finance.order_tender_splits WHERE order_id=target_order;
 IF NOT FOUND OR s.currency<>o.currency OR s.wallet_minor::numeric+s.cash_minor<>o.total_minor THEN RETURN NULL; END IF;
 SELECT * INTO i FROM commerce.effective_order_items WHERE order_id=target_order AND item_id=target_item;
 IF NOT FOUND OR i.line_total_minor<=0 THEN RETURN NULL; END IF;
 SELECT * INTO r FROM commerce.refund_inspection_facts WHERE order_id=target_order AND item_id=target_item;
 IF NOT FOUND OR r.condition<>'apparently_intact' OR r.inspected_at IS NULL OR r.quantity NOT BETWEEN 1 AND i.quantity
 THEN RETURN NULL; END IF;
 SELECT sum(line_total_minor::numeric),coalesce(sum(line_total_minor::numeric) FILTER(WHERE item_id<target_item),0),
  bool_and(unit_price_minor::numeric*quantity=line_total_minor)
 INTO gross,preceding,exact_lines FROM commerce.effective_order_items WHERE order_id=target_order;
 IF gross IS NULL OR gross<=0 OR exact_lines IS DISTINCT FROM true THEN RETURN NULL; END IF;
 line_net:=div(o.total_minor::numeric*(preceding+i.line_total_minor),gross)
   -div(o.total_minor::numeric*preceding,gross);
 amount:=div(line_net*r.quantity,i.quantity);
 IF amount<=0 THEN RETURN NULL; END IF;
 allocation:=finance.exact_tender_allocation(amount::bigint,s.wallet_minor,s.cash_minor,s.wallet_minor,s.cash_minor);
 IF allocation IS NULL THEN RETURN NULL; END IF;
 RETURN allocation||jsonb_build_object('amountMinor',amount::bigint);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mixed_return_allocation_preview(target_order bigint,target_item bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE page jsonb; detail jsonb; coupon jsonb; items jsonb:='[]'::jsonb;
 target bigint; allocation jsonb; effective record; lines jsonb; projection jsonb;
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
        IF detail->>'paymentState'='settled' AND detail ? 'paymentAllocation'
          AND (detail#>>'{paymentAllocation,walletMinor}')::bigint>0 THEN
          allocation:=finance.mixed_return_allocation_preview(target,(detail->>'itemId')::bigint);
          IF allocation IS NOT NULL THEN
            detail:=detail||jsonb_build_object('refundAllocationPreview',allocation);
          END IF;
        END IF;
        items:=items||jsonb_build_array(detail);
    END LOOP;
    RETURN jsonb_build_object('items',items,'more',page->'more','couponEvidenceIncluded',true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) FROM PUBLIC;
