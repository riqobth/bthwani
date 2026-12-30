-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION finance.capture_platform_offer() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE v finance.platform_offer_versions%ROWTYPE; o commerce.orders%ROWTYPE; beneficiary bigint;
BEGIN
 IF NEW.funding_source<>'platform' THEN RETURN NEW; END IF;
 SELECT * INTO v FROM finance.platform_offer_versions WHERE coupon_id=NEW.coupon_id;
 IF NOT FOUND OR NOT finance.platform_offer_available(NEW.coupon_id,NEW.currency)
  OR NEW.campaign_id IS DISTINCT FROM v.campaign_id OR NEW.discount_minor<=0 OR NEW.final_total_minor<=0
 THEN RAISE EXCEPTION 'Platform offer unavailable' USING ERRCODE='40001'; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=NEW.order_id;
 SELECT merchant_id INTO beneficiary FROM finance.order_beneficiaries WHERE order_id=NEW.order_id;
 IF o.handover_method IS DISTINCT FROM 'pickup' OR beneficiary IS NULL
 THEN RAISE EXCEPTION 'Platform offer requires wallet pickup' USING ERRCODE='40001'; END IF;
 INSERT INTO finance.platform_offer_allocations(order_id,version_id,merchant_id,currency,amount_minor)
 VALUES(NEW.order_id,v.id,beneficiary,NEW.currency,NEW.discount_minor);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.capture_platform_offer() FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.return_captured_coupon_snapshot(target_order bigint) RETURNS jsonb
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
    IF coupon.discount_type='buy_x_get_y' THEN
      SELECT sum((v->>'discountMinor')::numeric)::bigint INTO expected_discount
       FROM promotions.order_quantity_allocations a CROSS JOIN LATERAL jsonb_array_elements(a.allocation) v WHERE a.order_id=target_order;
    ELSE
    expected_discount:=CASE
      WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
      WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
        THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
      ELSE NULL END;
    END IF;
    IF n<1 OR n>50 OR exact_lines IS DISTINCT FROM true
      OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
      OR (coupon.funding_source IS DISTINCT FROM 'merchant' AND NOT
       (coupon.funding_source='platform' AND EXISTS(SELECT FROM finance.platform_offer_allocations a
        WHERE a.order_id=target_order AND a.currency=coupon.currency AND a.amount_minor=coupon.discount_minor)))
      OR coupon.released_at IS NOT NULL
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
      'finalTotalMinor',coupon.final_total_minor,'lineCount',n,'lines',lines)
       || CASE WHEN coupon.discount_type='buy_x_get_y' THEN (SELECT jsonb_build_object('quantityAllocations',a.allocation,'quantityFingerprint',a.fingerprint)
         FROM promotions.order_quantity_allocations a WHERE a.order_id=target_order) ELSE '{}'::jsonb END);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.return_captured_coupon_snapshot(target_order bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.adjusted_wallet_refund_candidate(target_order bigint,target_item bigint,partial boolean) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE
 o commerce.orders%ROWTYPE; i commerce.order_items%ROWTYPE; r commerce.refund_inspection_facts%ROWTYPE;
 e record; t finance.order_commission_terms%ROWTYPE; h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
 coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean; promo jsonb; return_snapshot jsonb; postings jsonb;
 lines jsonb; line_count bigint; gross numeric; offset_minor numeric; exact_lines boolean;
 customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
 merchant_key bigint; merchant_person bigint; original_fee bigint; fee bigint; net bigint; amount bigint; line_net bigint;
 version text; quantity_allocation jsonb; line_reward bigint; unit_discount bigint;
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
   OR (coupon.funding_source<>'merchant' AND coupon.funding_source<>'platform') OR coupon.released_at IS NOT NULL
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
  OR NOT EXISTS(SELECT FROM finance.order_beneficiaries b WHERE b.order_id=o.id AND b.merchant_id=merchant_key)
 THEN RETURN '409'::jsonb; END IF;

 -- Allocate net payment and settled commission over the effective lines using
 -- the same cumulative boundaries as the unadjusted partial-return policy.
 IF has_coupon AND coupon.discount_type='buy_x_get_y' THEN
  SELECT allocation INTO quantity_allocation FROM promotions.order_quantity_allocations WHERE order_id=target_order;
  IF quantity_allocation IS NULL THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(li.line_total_minor::numeric-coalesce((a.v->>'discountMinor')::numeric,0)),0)
   INTO offset_minor FROM commerce.effective_order_items li
   LEFT JOIN LATERAL (SELECT v FROM jsonb_array_elements(quantity_allocation) v WHERE (v->>'itemId')::bigint=li.item_id) a ON true
   WHERE li.order_id=target_order AND li.item_id<target_item;
  SELECT coalesce((v->>'rewardQuantity')::bigint,0),coalesce((v->>'unitDiscountMinor')::bigint,0)
   INTO line_reward,unit_discount FROM jsonb_array_elements(quantity_allocation) v WHERE (v->>'itemId')::bigint=target_item;
  line_reward:=coalesce(line_reward,0); unit_discount:=coalesce(unit_discount,0);
  IF partial THEN
   -- Reward units are returned first, including their captured discount.
   amount:=(r.quantity::numeric*i.unit_price_minor-least(r.quantity::bigint,line_reward)::numeric*unit_discount)::bigint;
  ELSE amount:=e.total_minor; offset_minor:=0; END IF;
 ELSE
 line_net:=(div(e.total_minor::numeric*(offset_minor+i.line_total_minor),gross)
            -div(e.total_minor::numeric*offset_minor,gross))::bigint;
 offset_minor:=div(e.total_minor::numeric*offset_minor,gross);
 IF partial THEN
  amount:=div(line_net::numeric*r.quantity,i.quantity)::bigint;
 ELSE
  amount:=e.total_minor; offset_minor:=0;
 END IF;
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
