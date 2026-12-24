-- +goose Up
-- Coupon-bearing evidence must be reviewed with the captured terms and all
-- exact lines. Unchanged orders without a coupon retain the original hash.
-- +goose StatementBegin
CREATE FUNCTION finance.return_captured_coupon_snapshot(target_order bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.return_captured_coupon_snapshot(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.return_evidence_snapshot(target_order bigint,target_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $$
    SELECT jsonb_build_object('detail',jsonb_build_object(
              'orderId',o.id,'storeId',o.store_id,'itemId',p.item_id,'title',i.title,'unit',i.unit,
              'soldQuantity',i.quantity,'returnedQuantity',p.quantity,'condition',p.condition,'inspectedAt',p.inspected_at,
              'reason',r.reason,'currency',o.currency,'orderTotalMinor',o.total_minor,'lineTotalMinor',i.line_total_minor,
              'paymentState',CASE
                WHEN h.id IS NOT NULL AND (h.reference_type<>'order_hold' OR h.reference_id<>o.id OR h.currency<>o.currency OR h.amount_minor<>o.total_minor)
                  OR x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>o.id OR x.currency<>o.currency OR x.amount_minor<>o.total_minor)
                  OR s.id IS NOT NULL AND (s.reference_type<>'order_settle' OR s.reference_id<>o.id OR s.currency<>o.currency OR s.amount_minor<>o.total_minor)
                  OR x.id IS NOT NULL AND s.id IS NOT NULL
                  OR h.id IS NULL AND (x.id IS NOT NULL OR s.id IS NOT NULL)
                  OR o.total_minor=0 AND h.id IS NOT NULL THEN 'evidence_conflict'
                WHEN o.total_minor=0 THEN 'not_required'
                WHEN x.id IS NOT NULL THEN 'released'
                WHEN s.id IS NOT NULL THEN 'settled'
                WHEN h.id IS NOT NULL THEN 'held'
                ELSE 'no_evidence' END,
              'holdEntryId',CASE WHEN h.reference_type='order_hold' AND h.reference_id=o.id THEN h.id END,
              'releaseEntryId',CASE WHEN x.reference_type='order_release' AND x.reference_id=o.id THEN x.id END,
              'settlementEntryId',CASE WHEN s.reference_type='order_settle' AND s.reference_id=o.id THEN s.id END),
        'hold',jsonb_build_array(h.id,h.reference_type,h.reference_id,h.currency,h.amount_minor),
        'release',jsonb_build_array(x.id,x.reference_type,x.reference_id,x.currency,x.amount_minor),
        'settlement',jsonb_build_array(s.id,s.reference_type,s.reference_id,s.currency,s.amount_minor)) || coalesce(finance.return_captured_coupon_snapshot(o.id)-'projection','{}'::jsonb)
            FROM commerce.return_inspections p
            JOIN commerce.orders o ON o.id=p.order_id
            JOIN commerce.order_items i ON i.order_id=p.order_id AND i.item_id=p.item_id
            JOIN commerce.after_delivery_reviews r ON r.order_id=p.order_id
            LEFT JOIN finance.journal_entries h ON h.idempotency_key='order_hold:' || p.order_id::text
            LEFT JOIN finance.journal_entries x ON x.idempotency_key='order_release:' || p.order_id::text
            LEFT JOIN finance.journal_entries s ON s.idempotency_key='order_settle:' || p.order_id::text
    WHERE p.order_id=target_order AND p.item_id=target_item AND p.inspected_at IS NOT NULL;
$$;

-- +goose StatementEnd

-- The existing page retains its authorization, ordering, and attestation.
-- This negotiated projection only exposes validated captured terms.
-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence_with_coupons(
    subject uuid,before_order bigint,before_item bigint,include_attestation boolean)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE page jsonb; detail jsonb; coupon jsonb; items jsonb:='[]'::jsonb;
BEGIN
    page:=finance.read_return_payment_evidence_page(subject,before_order,before_item,include_attestation);
    IF jsonb_typeof(page) IS DISTINCT FROM 'object' THEN RETURN page; END IF;
    FOR detail IN SELECT value FROM jsonb_array_elements(page->'items') LOOP
        coupon:=finance.return_captured_coupon_snapshot((detail->>'orderId')::bigint);
        IF coupon IS NOT NULL THEN
            detail:=detail||jsonb_build_object('coupon',coupon->'projection');
        END IF;
        items:=items||jsonb_build_array(detail);
    END LOOP;
    RETURN jsonb_build_object('items',items,'more',page->'more','couponEvidenceIncluded',true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(uuid,bigint,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.read_return_payment_evidence_with_coupons(uuid,bigint,bigint,boolean) TO scope_runtime;

-- Partial refunds require an approved allocation for every captured coupon,
-- including a discount that rounds to zero. Recorded receipts remain readable.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $$
DECLARE
  o commerce.orders%ROWTYPE; i commerce.order_items%ROWTYPE; r commerce.return_inspections%ROWTYPE;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; amount bigint;
  line_count bigint; line_sum numeric; line_offset numeric; line_snapshot jsonb; original_fee bigint; exact_lines boolean;
BEGIN
  SELECT * INTO o FROM commerce.orders WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.order_items WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.return_inspections WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT count(*),coalesce(sum(line_total_minor::numeric),0),
    coalesce(sum(line_total_minor::numeric) FILTER (WHERE item_id<target_item),0),
    jsonb_agg(jsonb_build_array(item_id,unit_price_minor,quantity,line_total_minor) ORDER BY item_id),
    bool_and(unit_price_minor::numeric*quantity=line_total_minor)
    INTO line_count,line_sum,line_offset,line_snapshot,exact_lines FROM commerce.order_items WHERE order_id=target_order;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity>i.quantity OR i.line_total_minor<=0
    OR line_sum<>o.total_minor OR exact_lines IS DISTINCT FROM true
    OR EXISTS (SELECT FROM promotions.order_redemptions WHERE order_id=target_order)
    OR (r.quantity=i.quantity AND i.line_total_minor=o.total_minor)
    OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  THEN RETURN '409'::jsonb; END IF;
  return_snapshot:=finance.return_evidence_snapshot(target_order,target_item);
  IF return_snapshot IS NULL OR NOT EXISTS (SELECT FROM finance.return_evidence_attestations a
    WHERE a.order_id=target_order AND a.item_id=target_item
      AND a.evidence_version=finance.return_evidence_version(return_snapshot) AND a.snapshot=return_snapshot)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO t FROM finance.order_commission_terms WHERE order_id=target_order;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF t.source<>'preview_agreement' OR NOT EXISTS (
    SELECT FROM finance.store_agreement_versions v
    JOIN finance.agreement_activations a ON a.version_id=v.id
    WHERE v.id=t.agreement_version_id AND v.scope='synthetic_preview'
      AND v.store_id=o.store_id AND v.currency=o.currency AND v.commission_bps=t.commission_bps
      AND v.payment_mode='wallet' AND v.collector='platform' AND v.rounding='truncate_minor'
      AND v.commission_basis='order_total' AND a.effective @> t.captured_at
  ) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  IF h.reference_type<>'order_hold' OR h.reference_id<>target_order OR h.currency<>o.currency
    OR h.amount_minor<>o.total_minor OR s.reference_type<>'order_settle' OR s.reference_id<>target_order
    OR s.currency<>o.currency OR s.amount_minor<>o.total_minor
    OR s.settled_commission_bps IS DISTINCT FROM t.commission_bps
    OR EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text)
  THEN RETURN '409'::jsonb; END IF;
  original_fee:=trunc(o.total_minor::numeric*t.commission_bps::numeric/10000)::bigint;
  fee:=original_fee;
  net:=o.total_minor-fee;
  SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer'
    AND owner_id=o.customer_person_id AND account_kind='available' AND currency=o.currency;
  SELECT id INTO escrow_acc FROM finance.accounts WHERE owner_type='platform'
    AND owner_id=0 AND account_kind='escrow' AND currency=o.currency;
  -- Debit the beneficiary actually credited by the original settlement.
  SELECT a.id,a.owner_id INTO merchant_acc,merchant_id FROM finance.postings p
    JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=s.id AND p.amount_minor=net AND a.owner_type='merchant'
      AND a.account_kind='available' AND a.currency=o.currency;
  SELECT person_id INTO merchant_person FROM merchants.merchants WHERE id=merchant_id;
  IF merchant_person IS NULL THEN RETURN '409'::jsonb; END IF;
  IF fee>0 THEN
    SELECT id INTO revenue_acc FROM finance.accounts WHERE owner_type='platform'
      AND owner_id=0 AND account_kind='revenue' AND currency=o.currency;
  END IF;
  IF customer_acc IS NULL OR escrow_acc IS NULL OR merchant_acc IS NULL OR (fee>0 AND revenue_acc IS NULL)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=h.id)<>2
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=customer_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=h.id AND account_id=escrow_acc AND amount_minor=o.total_minor)
    OR (SELECT count(*) FROM finance.postings WHERE entry_id=s.id)<>(2+(CASE WHEN fee>0 THEN 1 ELSE 0 END))
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=escrow_acc AND amount_minor=-o.total_minor)
    OR NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=merchant_acc AND amount_minor=net)
    OR (fee>0 AND NOT EXISTS (SELECT FROM finance.postings WHERE entry_id=s.id AND account_id=revenue_acc AND amount_minor=fee))
  THEN RETURN '409'::jsonb; END IF;
  SELECT jsonb_agg(jsonb_build_array(p.entry_id,p.account_id,p.amount_minor,a.owner_type,a.owner_id,a.account_kind,a.currency)
                   ORDER BY p.entry_id,p.account_id)
    INTO posting_snapshot FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id IN(h.id,s.id);
  ver:=finance.return_evidence_version(jsonb_build_object('return',return_snapshot,'terms',to_jsonb(t),
       'hold',to_jsonb(h),'settlement',to_jsonb(s),'postings',posting_snapshot,
       'merchantId',merchant_id,'merchantPerson',merchant_person,'customerPerson',o.customer_person_id)
       || CASE WHEN line_count>1 THEN jsonb_build_object('lines',line_snapshot) ELSE '{}'::jsonb END);
  -- Require an exact unit price. Allocate the original settled commission
  -- using integer division, rounding down. The remainder
  -- stays with the unreturned units, preserving the original total and fee.
  amount:=i.unit_price_minor*r.quantity;
  fee:=(div(original_fee::numeric*(line_offset+amount),o.total_minor::numeric)
       -div(original_fee::numeric*line_offset,o.total_minor::numeric))::bigint;
  net:=amount-fee;
  IF amount<=0 OR net<0 OR fee<0 OR fee>amount THEN RETURN '409'::jsonb; END IF;
  IF (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=customer_acc)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=revenue_acc)<fee)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('status','eligible','orderId',o.id,'itemId',i.item_id,'currency',o.currency,
    'soldQuantity',i.quantity,'returnedQuantity',r.quantity,'amountMinor',amount,'walletMinor',amount,'cashMinor',0,'merchantMinor',net,'platformMinor',fee,'holdEntryId',h.id,
    'settlementEntryId',s.id,'evidenceVersion',ver,'customerAccount',customer_acc,
    'merchantAccount',merchant_acc,'revenueAccount',revenue_acc,'merchantNet',net,'fee',fee,
    'customerPerson',o.customer_person_id,'merchantPerson',merchant_person);
END;
$$;
-- +goose StatementEnd

-- Coupon review requires an explicit acknowledgement at the write owner.
-- Old callers retain the original signature and cannot attest coupon orders.
-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_coupon_evidence(subject uuid,target_order bigint,target_item bigint,expected_version text,coupon_reviewed boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; snapshot jsonb; current_version text;
BEGIN
    IF expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$' THEN RETURN '400'::jsonb; END IF;

    SELECT op.id INTO actor FROM identity.identity_links l
    JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF op,l;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    -- Payment hold, release and settlement serialize on this same order.
    PERFORM 1 FROM commerce.orders WHERE id=target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    -- The legacy writer cannot attest coupon terms it did not display.
    IF (EXISTS (SELECT FROM promotions.order_redemptions WHERE order_id=target_order))
       IS DISTINCT FROM coupon_reviewed THEN RETURN '409'::jsonb; END IF;
    PERFORM 1 FROM promotions.order_redemptions WHERE order_id=target_order FOR SHARE;
    PERFORM 1 FROM commerce.order_items WHERE order_id=target_order ORDER BY item_id FOR SHARE;
    snapshot:=finance.return_evidence_snapshot(target_order,target_item);
    IF snapshot IS NULL THEN RETURN '404'::jsonb; END IF;
    current_version:=finance.return_evidence_version(snapshot);
    IF current_version<>expected_version THEN RETURN '409'::jsonb; END IF;
    INSERT INTO finance.return_evidence_attestations(order_id,item_id,evidence_version,snapshot,attested_by)
    VALUES(target_order,target_item,current_version,snapshot,actor)
    ON CONFLICT(order_id,item_id,evidence_version) DO NOTHING;
    RETURN finance.return_evidence_attestation(target_order,target_item,current_version);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_coupon_evidence(uuid,bigint,bigint,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.attest_return_coupon_evidence(uuid,bigint,bigint,text,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.attest_return_evidence(subject uuid,target_order bigint,target_item bigint,expected_version text)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT finance.attest_return_coupon_evidence(subject,target_order,target_item,expected_version,false);
$$;
-- +goose StatementEnd
