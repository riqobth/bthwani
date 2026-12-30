-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.quote_order_item_removal(target_order bigint,item_ids bigint[]) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; e record; t record; p jsonb; r finance.cod_reservations%ROWTYPE;
 s numeric; exact_lines boolean; all_n bigint; matched bigint; total numeric; w numeric; c numeric; delta bigint;
 held boolean; h bigint; reservation jsonb; original_wallet bigint; original_cash bigint;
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
    OR mod(total*original_wallet,o.total_minor)<>0 THEN RETURN NULL; END IF;
  w:=total*original_wallet/o.total_minor; c:=total-w;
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
