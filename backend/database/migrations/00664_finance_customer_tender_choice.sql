-- +goose Up
-- Choice is available only in explicitly reviewed synthetic agreements.
ALTER TABLE finance.store_agreement_versions DROP CONSTRAINT store_agreement_versions_payment_mode_check;
ALTER TABLE finance.store_agreement_versions ADD CONSTRAINT store_agreement_versions_payment_mode_check
 CHECK (payment_mode IN ('wallet','cash','mixed','choice') AND (payment_mode<>'choice' OR scope='synthetic_preview'));

-- +goose StatementBegin
CREATE FUNCTION finance.agreement_allows_tender(agreement_mode text, tender text) RETURNS boolean
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(tender IN ('wallet','cash','mixed') AND (agreement_mode=tender OR agreement_mode='choice'),false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.agreement_allows_tender(agreement_mode text, tender text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.platform_cash_selected(target_order bigint) RETURNS boolean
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
      AND ((s.mode='cash' AND finance.agreement_allows_tender(v.payment_mode,'cash')) OR
           (s.mode='mixed' AND finance.agreement_allows_tender(v.payment_mode,'mixed') AND finance.mixed_wallet_held(o.id)))
  );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_cash_selected(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_acceptance_ready(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((
  SELECT CASE WHEN o.total_minor=0 THEN o.handover_method='pickup'
   WHEN EXISTS(SELECT FROM finance.order_tenders t WHERE t.order_id=o.id)
    THEN finance.platform_cash_selected(o.id)
   ELSE finance.agreement_allows_tender(coalesce(v.payment_mode,'wallet'),'wallet')
    AND finance.wallet_order_transfer_evidence(o.id,false)
   END
  FROM commerce.orders o JOIN finance.order_commission_terms t ON t.order_id=o.id
  LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
  WHERE o.id=target_order AND o.status='pending'
   AND NOT EXISTS(SELECT FROM finance.journal_entries e WHERE e.idempotency_key IN
     ('order_release:'||o.id::text,'order_settle:'||o.id::text))
 ),false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_acceptance_ready(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_cancellation_effect(target_order bigint) RETURNS text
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
         AND v.commission_bps=c.commission_bps AND finance.agreement_allows_tender(v.payment_mode,coalesce(
           (SELECT t.mode FROM finance.order_tenders t WHERE t.order_id=o.id),'wallet')))))
   OR EXISTS (
     SELECT FROM finance.order_tenders t
     JOIN finance.order_commission_terms c ON c.order_id=t.order_id
     LEFT JOIN finance.store_agreement_versions v ON v.id=c.agreement_version_id
     LEFT JOIN finance.order_tender_splits s ON s.order_id=t.order_id
     WHERE t.order_id=o.id AND (v.id IS NULL OR v.currency<>o.currency OR NOT finance.agreement_allows_tender(v.payment_mode,t.mode)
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
CREATE OR REPLACE FUNCTION finance.order_payment_terms_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS (
  SELECT FROM commerce.orders o JOIN finance.order_commission_terms c ON c.order_id=o.id
  LEFT JOIN finance.store_agreement_versions v ON v.id=c.agreement_version_id
  WHERE o.id=target_order AND (
   (c.agreement_version_id IS NULL AND c.source IN ('preview_configured','preview_default')
    AND NOT EXISTS(SELECT FROM finance.order_tenders t WHERE t.order_id=o.id))
   OR (v.id IS NOT NULL AND v.store_id=o.store_id AND v.currency=o.currency
    AND v.commission_bps=c.commission_bps AND finance.agreement_allows_tender(v.payment_mode,coalesce(
     (SELECT t.mode FROM finance.order_tenders t WHERE t.order_id=o.id),'wallet'))))
   AND NOT EXISTS (
    SELECT FROM finance.order_tenders t LEFT JOIN finance.order_tender_splits s ON s.order_id=t.order_id
    WHERE t.order_id=o.id AND (
     (t.mode='mixed' AND (s.order_id IS NULL OR s.currency<>o.currency OR s.wallet_minor::numeric+s.cash_minor<>o.total_minor))
     OR (t.mode<>'mixed' AND s.order_id IS NOT NULL)))
   AND NOT EXISTS (SELECT FROM finance.order_tender_splits s WHERE s.order_id=o.id
    AND NOT EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=o.id AND t.mode='mixed'))
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_payment_terms_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.unadjusted_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
DECLARE
  o commerce.refund_order_facts%ROWTYPE; i commerce.refund_line_facts%ROWTYPE; r commerce.refund_inspection_facts%ROWTYPE;
  coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; n bigint;
BEGIN
  IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p
    JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
    WHERE p.order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO o FROM commerce.refund_order_facts WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.refund_line_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.refund_inspection_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
  has_coupon:=FOUND;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity<>i.quantity
    OR (NOT has_coupon AND i.line_total_minor<>o.total_minor)
    OR EXISTS (SELECT FROM commerce.refund_line_facts WHERE order_id=target_order
      AND (unit_price_minor::numeric*quantity<>line_total_minor OR (item_id<>target_item AND line_total_minor<>0)))
    OR finance.order_payment_source(target_order) IS DISTINCT FROM 'wallet'
  THEN RETURN '409'::jsonb; END IF;
  -- A full return of one line requires no allocation across items. Refund
  -- only the original net payment. Coupon eligibility today is irrelevant.
  IF has_coupon AND (
    (SELECT count(*) FROM commerce.refund_line_facts WHERE order_id=target_order)<>1
    OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
    OR NOT EXISTS (SELECT FROM promotions.coupons c WHERE c.id=coupon.coupon_id
      AND c.store_id=o.store_id AND c.code=coupon.code)
    OR coupon.funding_source IS DISTINCT FROM 'merchant' OR coupon.released_at IS NOT NULL
    OR coupon.subtotal_minor IS DISTINCT FROM i.line_total_minor
    OR coupon.final_total_minor IS DISTINCT FROM o.total_minor
    OR coupon.discount_minor::numeric IS DISTINCT FROM coupon.subtotal_minor::numeric-o.total_minor
    OR coupon.discount_minor IS DISTINCT FROM CASE
      WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
      WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
        THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
      ELSE NULL END
  ) THEN RETURN '409'::jsonb; END IF;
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
      AND finance.agreement_allows_tender(v.payment_mode,'wallet') AND v.collector='platform' AND v.rounding='truncate_minor'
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
  fee:=trunc(o.total_minor::numeric*t.commission_bps::numeric/10000)::bigint;
  net:=o.total_minor-fee;
  SELECT id INTO customer_acc FROM finance.accounts WHERE owner_type='customer'
    AND owner_id=o.customer_person_id AND account_kind='available' AND currency=o.currency;
  SELECT id INTO escrow_acc FROM finance.accounts WHERE owner_type='platform'
    AND owner_id=0 AND account_kind='escrow' AND currency=o.currency;
  -- Debit the beneficiary actually credited by the original settlement.
  SELECT a.id,a.owner_id INTO merchant_acc,merchant_id FROM finance.postings p
    JOIN finance.accounts a ON a.id=p.account_id
    WHERE p.entry_id=s.id AND p.amount_minor=net AND a.owner_type='merchant'
      AND a.account_kind='available' AND a.currency=o.currency
      AND a.owner_id=(SELECT b.merchant_id FROM finance.order_beneficiaries b WHERE b.order_id=o.id);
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
       || CASE WHEN has_coupon THEN jsonb_build_object('coupon',to_jsonb(coupon),
            'line',jsonb_build_array(i.item_id,i.unit_price_minor,i.quantity,i.line_total_minor))
          ELSE '{}'::jsonb END);
  IF (SELECT balance_minor::numeric+o.total_minor FROM finance.accounts WHERE id=customer_acc)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merchant_acc)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=revenue_acc)<fee)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('status','eligible','orderId',o.id,'itemId',i.item_id,'currency',o.currency,
    'amountMinor',o.total_minor,'walletMinor',o.total_minor,'cashMinor',0,'merchantMinor',net,'platformMinor',fee,'holdEntryId',h.id,
    'settlementEntryId',s.id,'evidenceVersion',ver,'customerAccount',customer_acc,
    'merchantAccount',merchant_acc,'revenueAccount',revenue_acc,'merchantNet',net,'fee',fee,
    'customerPerson',o.customer_person_id,'merchantPerson',merchant_person);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.unadjusted_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.unadjusted_partial_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
DECLARE
  o commerce.refund_order_facts%ROWTYPE; i commerce.refund_line_facts%ROWTYPE; r commerce.refund_inspection_facts%ROWTYPE;
  coupon promotions.order_redemptions%ROWTYPE; has_coupon boolean;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; amount bigint;
  line_count bigint; line_sum numeric; line_offset numeric; line_net bigint; line_snapshot jsonb; original_fee bigint; exact_lines boolean;
BEGIN
  IF EXISTS(SELECT FROM commerce.order_item_removal_proposals p
    JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
    WHERE p.order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  IF EXISTS(SELECT FROM commerce.refund_measured_orders WHERE order_id=target_order) THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO o FROM commerce.refund_order_facts WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.refund_line_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.refund_inspection_facts WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT count(*),coalesce(sum(line_total_minor::numeric),0),
    coalesce(sum(line_total_minor::numeric) FILTER (WHERE item_id<target_item),0),
    jsonb_agg(jsonb_build_array(item_id,unit_price_minor,quantity,line_total_minor) ORDER BY item_id),
    bool_and(unit_price_minor::numeric*quantity=line_total_minor)
    INTO line_count,line_sum,line_offset,line_snapshot,exact_lines FROM commerce.refund_line_facts WHERE order_id=target_order;
  SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
  has_coupon:=FOUND;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity>i.quantity OR i.line_total_minor<=0
    OR exact_lines IS DISTINCT FROM true
    OR (NOT has_coupon AND (line_sum<>o.total_minor OR (r.quantity=i.quantity AND i.line_total_minor=o.total_minor)))
    OR (has_coupon AND ((line_count=1 AND r.quantity=i.quantity) OR line_sum<=0
      OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
      OR coupon.funding_source IS DISTINCT FROM 'merchant' OR coupon.released_at IS NOT NULL
      OR coupon.subtotal_minor IS DISTINCT FROM line_sum OR coupon.final_total_minor IS DISTINCT FROM o.total_minor
      OR coupon.discount_minor::numeric IS DISTINCT FROM coupon.subtotal_minor::numeric-o.total_minor
      OR NOT EXISTS (SELECT FROM promotions.coupons c WHERE c.id=coupon.coupon_id
        AND c.store_id=o.store_id AND c.code=coupon.code)
      OR coupon.discount_minor IS DISTINCT FROM CASE
        WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
        WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
          THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
        ELSE NULL END))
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
      AND finance.agreement_allows_tender(v.payment_mode,'wallet') AND v.collector='platform' AND v.rounding='truncate_minor'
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
       || CASE WHEN line_count>1 THEN jsonb_build_object('lines',line_snapshot) ELSE '{}'::jsonb END
       || CASE WHEN has_coupon THEN jsonb_build_object('coupon',to_jsonb(coupon),'lines',line_snapshot) ELSE '{}'::jsonb END);
  -- Allocate captured net payment by cumulative gross value in item-id order.
  -- Adjacent line boundaries share the same rounded value, preserving the total.
  IF has_coupon THEN
    line_net:=(div(o.total_minor::numeric*(line_offset+i.line_total_minor),line_sum)
               -div(o.total_minor::numeric*line_offset,line_sum))::bigint;
    line_offset:=div(o.total_minor::numeric*line_offset,line_sum);
    amount:=div(line_net::numeric*r.quantity,i.quantity)::bigint;
  ELSE
    amount:=i.unit_price_minor*r.quantity;
  END IF;
  -- Allocate the original settled commission using the same net boundaries.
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
REVOKE ALL ON FUNCTION finance.unadjusted_partial_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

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
   AND v.currency=o.currency AND v.commission_bps=t.commission_bps AND finance.agreement_allows_tender(v.payment_mode,'wallet')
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

