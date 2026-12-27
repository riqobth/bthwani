-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$' THEN RETURN '400'::jsonb; END IF;
 -- Scope the caller before checking which kind of order exists.
 PERFORM 1 FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.record_return_coupon_attestation(subject,target_order,target_item,expected_version,coupon_reviewed);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.record_return_coupon_attestation(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.record_return_coupon_attestation(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT finance.attest_return_coupon_evidence(subject,target_order,target_item,expected_version,false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF reviewed_quantity IS NULL OR reviewed_quantity IS DISTINCT FROM
   commerce.measured_quantity_projection(target_order,target_item)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.record_return_coupon_attestation(subject,target_order,target_item,expected_version,false);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE o.id=target_order AND l.provider_subject=subject) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE o.id=target_order AND l.provider_subject=subject) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.partial_inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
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
      AND a.owner_id=(SELECT so.merchant_id FROM merchants.store_owners so WHERE so.store_id=o.store_id);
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
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.inspected_wallet_refund_json(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
  SELECT jsonb_build_object('status','recorded','requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  FROM finance.inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_json(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.partial_inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) RETURNS jsonb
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
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.partial_inspected_wallet_refund_json(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
  SELECT jsonb_build_object('status','recorded','soldQuantity',r.sold_quantity,'returnedQuantity',r.returned_quantity,'requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  FROM finance.partial_inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_json(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; actor bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  result:=finance.inspected_wallet_refund_json(target_order,target_item);
  IF result IS NOT NULL THEN RETURN result; END IF;
  result:=finance.inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(result)='object' THEN
    IF actor IN ((result->>'customerPerson')::bigint,(result->>'merchantPerson')::bigint) THEN RETURN '403'::jsonb; END IF;
    RETURN result-ARRAY['customerAccount','merchantAccount','revenueAccount','merchantNet','fee','customerPerson','merchantPerson'];
  END IF;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; actor bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  result:=finance.partial_inspected_wallet_refund_json(target_order,target_item);
  IF result IS NOT NULL THEN RETURN result; END IF;
  result:=finance.partial_inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(result)='object' THEN
    IF actor IN ((result->>'customerPerson')::bigint,(result->>'merchantPerson')::bigint) THEN RETURN '403'::jsonb; END IF;
    RETURN result-ARRAY['customerAccount','merchantAccount','revenueAccount','merchantNet','fee','customerPerson','merchantPerson'];
  END IF;
  RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE cutoff timestamptz;
BEGIN
    IF NOT EXISTS (SELECT FROM identity.identity_links l
        JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
        WHERE l.provider_subject=subject) THEN RETURN '403'::jsonb; END IF;
    IF (before_order IS NULL)<>(before_item IS NULL) THEN RETURN '400'::jsonb; END IF;
    IF before_order IS NOT NULL THEN
        cutoff:=commerce.return_inspection_cursor(before_order,before_item);
        IF cutoff IS NULL THEN RETURN '404'::jsonb; END IF;
    END IF;
    RETURN (
        WITH selected AS MATERIALIZED (
            SELECT * FROM commerce.return_inspections_before(cutoff,before_order,before_item)
        ), page AS (
            SELECT * FROM selected ORDER BY inspected_at DESC,order_id DESC,item_id DESC LIMIT 20
        ), snapshots AS MATERIALIZED (
            SELECT p.order_id,p.item_id,p.inspected_at,finance.return_evidence_snapshot(p.order_id,p.item_id) AS snapshot
            FROM page p
        ), evidence AS (
            SELECT e.order_id,e.item_id,e.inspected_at,(e.snapshot->'detail')
              ||CASE WHEN e.snapshot ? 'measured' THEN jsonb_build_object('measuredQuantity',e.snapshot->'measured') ELSE '{}'::jsonb END
              ||CASE WHEN include_attestation THEN jsonb_build_object('attestation',
                  finance.return_evidence_attestation(e.order_id,e.item_id,finance.return_evidence_version(e.snapshot)))
                ELSE '{}'::jsonb END AS detail
            FROM snapshots e
        )
        SELECT jsonb_build_object('items',coalesce(jsonb_agg(detail ORDER BY inspected_at DESC,order_id DESC,item_id DESC),'[]'::jsonb),
          'more',(SELECT count(*)>20 FROM selected)) FROM evidence
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.refund_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; previous finance.inspected_wallet_refunds%ROWTYPE; candidate jsonb;
  cust bigint; merch bigint; rev bigint; net bigint; fee bigint; amount bigint; entry bigint; curr text; merchant_person bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'
    OR expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$'
    OR reason IS DISTINCT FROM 'full_return_verified' THEN RETURN '400'::jsonb; END IF;
  -- Global request identity fences reuse across orders, including concurrent requests.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:inspected-refund:'||request_key::text,0));
  PERFORM 1 FROM commerce.refund_order_facts WHERE id=target_order FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  -- Order cancellation releases a coupon under the same order lock. Keep
  -- its captured evidence stable through the financial posting as well.
  PERFORM 1 FROM promotions.order_redemptions WHERE order_id=target_order FOR SHARE;
  IF EXISTS (SELECT FROM finance.partial_inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO previous FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order LIMIT 1;
  IF FOUND THEN
    IF previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
      AND previous.evidence_version=expected_version AND previous.reason=reason AND previous.approved_by=actor
    THEN RETURN finance.inspected_wallet_refund_json(target_order,target_item); END IF;
    RETURN '409'::jsonb;
  END IF;
  -- Settlement credits the Store owner. Serialize any ownership or Person
  -- changes with the new posting, using the same mapping as settlement.
  PERFORM 1 FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id=so.merchant_id
    JOIN commerce.refund_order_facts o ON o.store_id=so.store_id
    WHERE o.id=target_order FOR SHARE OF so,m;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  candidate:=finance.inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(candidate)<>'object' THEN RETURN candidate; END IF;
  SELECT m.person_id INTO merchant_person FROM merchants.merchants m
    JOIN finance.accounts a ON a.owner_type='merchant' AND a.owner_id=m.id
    WHERE a.id=(candidate->>'merchantAccount')::bigint FOR SHARE OF m;
  IF NOT FOUND OR merchant_person IS DISTINCT FROM (candidate->>'merchantPerson')::bigint THEN RETURN '409'::jsonb; END IF;
  IF actor IN ((candidate->>'customerPerson')::bigint,merchant_person) THEN RETURN '403'::jsonb; END IF;
  IF candidate->>'evidenceVersion' IS DISTINCT FROM expected_version THEN RETURN '409'::jsonb; END IF;
  cust:=(candidate->>'customerAccount')::bigint; merch:=(candidate->>'merchantAccount')::bigint;
  rev:=(candidate->>'revenueAccount')::bigint; net:=(candidate->>'merchantNet')::bigint;
  fee:=(candidate->>'fee')::bigint; amount:=(candidate->>'amountMinor')::bigint; curr:=candidate->>'currency';
  PERFORM id FROM finance.accounts WHERE id IN(cust,merch,rev) ORDER BY id FOR UPDATE;
  -- Recheck balances after waiting for competing payouts or transfers.
  IF (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=cust)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merch)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=rev)<fee)
  THEN RETURN '409'::jsonb; END IF;
  entry:=finance.next_entry('order_refund:'||target_order::text,'order_refund',target_order,curr,amount);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,cust,amount),(entry,merch,-net);
  IF fee>0 THEN INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,rev,-fee); END IF;
  UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=cust;
  UPDATE finance.accounts SET balance_minor=balance_minor-net WHERE id=merch;
  IF fee>0 THEN UPDATE finance.accounts SET balance_minor=balance_minor-fee WHERE id=rev; END IF;
  INSERT INTO finance.inspected_wallet_refunds(order_id,item_id,request_id,evidence_version,reason,approved_by,
    hold_entry_id,settlement_entry_id,refund_entry_id,currency,amount_minor,merchant_minor,platform_minor)
    VALUES(target_order,target_item,request_key,expected_version,reason,actor,(candidate->>'holdEntryId')::bigint,
      (candidate->>'settlementEntryId')::bigint,entry,curr,amount,net,fee);
  RETURN finance.inspected_wallet_refund_json(target_order,target_item);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.refund_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.refund_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; previous finance.partial_inspected_wallet_refunds%ROWTYPE; candidate jsonb;
  cust bigint; merch bigint; rev bigint; net bigint; fee bigint; amount bigint; entry bigint; curr text; merchant_person bigint;
BEGIN
  actor:=finance.synthetic_refund_approver(subject);
  IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
  IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'
    OR expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$'
    OR reason IS DISTINCT FROM 'partial_return_verified' THEN RETURN '400'::jsonb; END IF;
  -- Global request identity fences reuse across orders, including concurrent requests.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:inspected-refund:'||request_key::text,0));
  PERFORM 1 FROM commerce.refund_order_facts WHERE id=target_order FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF EXISTS (SELECT FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order)
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO previous FROM finance.partial_inspected_wallet_refunds WHERE request_id=request_key OR (order_id=target_order AND item_id=target_item) LIMIT 1;
  IF FOUND THEN
    IF previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
      AND previous.evidence_version=expected_version AND previous.reason=reason AND previous.approved_by=actor
    THEN RETURN finance.partial_inspected_wallet_refund_json(target_order,target_item); END IF;
    RETURN '409'::jsonb;
  END IF;
  candidate:=finance.partial_inspected_wallet_refund_candidate(target_order,target_item);
  IF jsonb_typeof(candidate)<>'object' THEN RETURN candidate; END IF;
  SELECT m.person_id INTO merchant_person FROM merchants.merchants m
    JOIN finance.accounts a ON a.owner_type='merchant' AND a.owner_id=m.id
    WHERE a.id=(candidate->>'merchantAccount')::bigint FOR SHARE OF m;
  IF NOT FOUND OR merchant_person IS DISTINCT FROM (candidate->>'merchantPerson')::bigint THEN RETURN '409'::jsonb; END IF;
  IF actor IN ((candidate->>'customerPerson')::bigint,merchant_person) THEN RETURN '403'::jsonb; END IF;
  IF candidate->>'evidenceVersion' IS DISTINCT FROM expected_version THEN RETURN '409'::jsonb; END IF;
  cust:=(candidate->>'customerAccount')::bigint; merch:=(candidate->>'merchantAccount')::bigint;
  rev:=(candidate->>'revenueAccount')::bigint; net:=(candidate->>'merchantNet')::bigint;
  fee:=(candidate->>'fee')::bigint; amount:=(candidate->>'amountMinor')::bigint; curr:=candidate->>'currency';
  PERFORM id FROM finance.accounts WHERE id IN(cust,merch,rev) ORDER BY id FOR UPDATE;
  -- Recheck balances after waiting for competing payouts or transfers.
  IF (SELECT balance_minor::numeric+amount FROM finance.accounts WHERE id=cust)>9007199254740991
    OR (SELECT balance_minor FROM finance.accounts WHERE id=merch)<net
    OR (fee>0 AND (SELECT balance_minor FROM finance.accounts WHERE id=rev)<fee)
  THEN RETURN '409'::jsonb; END IF;
  entry:=finance.next_entry('partial_order_refund:'||target_order::text||
    CASE WHEN (SELECT count(*) FROM commerce.refund_line_facts WHERE order_id=target_order)>1
      THEN ':'||target_item::text ELSE '' END,'order_refund',target_order,curr,amount);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,cust,amount);
  IF net>0 THEN INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,merch,-net); END IF;
  IF fee>0 THEN INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,rev,-fee); END IF;
  UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=cust;
  UPDATE finance.accounts SET balance_minor=balance_minor-net WHERE id=merch;
  IF fee>0 THEN UPDATE finance.accounts SET balance_minor=balance_minor-fee WHERE id=rev; END IF;
  INSERT INTO finance.partial_inspected_wallet_refunds(order_id,item_id,request_id,evidence_version,reason,approved_by,
    hold_entry_id,settlement_entry_id,refund_entry_id,currency,sold_quantity,returned_quantity,amount_minor,merchant_minor,platform_minor)
    VALUES(target_order,target_item,request_key,expected_version,reason,actor,(candidate->>'holdEntryId')::bigint,
      (candidate->>'settlementEntryId')::bigint,entry,curr,(candidate->>'soldQuantity')::integer,
      (candidate->>'returnedQuantity')::integer,amount,net,fee);
  RETURN finance.partial_inspected_wallet_refund_json(target_order,target_item);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) TO scope_runtime;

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

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_refund_approver(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
  SELECT op.person_id INTO actor FROM identity.identity_links l
  JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
  JOIN finance.synthetic_refund_approvers g ON g.person_id=op.person_id AND g.enabled
  WHERE l.provider_subject=subject FOR SHARE OF l,op,g;
  RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.synthetic_refund_approver(subject uuid) FROM PUBLIC;
