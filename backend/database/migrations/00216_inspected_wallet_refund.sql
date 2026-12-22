-- +goose Up
-- Synthetic full return only. Real refund policies and provider transfers remain unapproved.
ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check
  CHECK(reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
    'payout_hold','payout_release','payout_settle','captain_earn','order_refund'));

CREATE TABLE finance.synthetic_refund_approvers (
  person_id bigint PRIMARY KEY REFERENCES identity.people(id),
  enabled boolean NOT NULL DEFAULT true
);
CREATE TABLE finance.inspected_wallet_refunds (
  order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
  item_id bigint NOT NULL,
  request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
  evidence_version text NOT NULL CHECK(evidence_version ~ '^[a-f0-9]{64}$'),
  reason text NOT NULL CHECK(reason='full_return_verified'),
  approved_by bigint NOT NULL REFERENCES identity.people(id),
  hold_entry_id bigint NOT NULL REFERENCES finance.journal_entries(id),
  settlement_entry_id bigint NOT NULL REFERENCES finance.journal_entries(id),
  refund_entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id),
  currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
  amount_minor bigint NOT NULL CHECK(amount_minor BETWEEN 1 AND 9007199254740991),
  merchant_minor bigint NOT NULL CHECK(merchant_minor>0),
  platform_minor bigint NOT NULL CHECK(platform_minor>=0),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK(merchant_minor::numeric+platform_minor=amount_minor),
  FOREIGN KEY(order_id,item_id) REFERENCES commerce.return_inspections(order_id,item_id)
);
CREATE TRIGGER preserve_inspected_wallet_refund BEFORE UPDATE OR DELETE ON finance.inspected_wallet_refunds
  FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();
REVOKE ALL ON finance.synthetic_refund_approvers,finance.inspected_wallet_refunds FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.synthetic_refund_approver(subject uuid) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.synthetic_refund_approver(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.inspected_wallet_refund_json(target_order bigint,target_item bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $$
  SELECT jsonb_build_object('status','recorded','requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  FROM finance.inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_json(bigint,bigint) FROM PUBLIC,scope_runtime;

-- The preview binds the immutable original entries, their actual posting identities
-- and captured terms. Account balances are checked separately and never hashed.
-- +goose StatementBegin
CREATE FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $$
DECLARE
  o commerce.orders%ROWTYPE; i commerce.order_items%ROWTYPE; r commerce.return_inspections%ROWTYPE;
  h finance.journal_entries%ROWTYPE; s finance.journal_entries%ROWTYPE;
  t finance.order_commission_terms%ROWTYPE; return_snapshot jsonb; ver text; posting_snapshot jsonb;
  customer_acc bigint; merchant_acc bigint; revenue_acc bigint; escrow_acc bigint;
  merchant_id bigint; merchant_person bigint; fee bigint; net bigint; n bigint;
BEGIN
  SELECT * INTO o FROM commerce.orders WHERE id=target_order;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO i FROM commerce.order_items WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO r FROM commerce.return_inspections WHERE order_id=target_order AND item_id=target_item;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF o.status<>'completed' OR o.total_minor<=0 OR r.condition IS DISTINCT FROM 'apparently_intact'
    OR r.inspected_at IS NULL OR r.quantity<>i.quantity OR i.line_total_minor<>o.total_minor
    OR (SELECT count(*) FROM commerce.order_items WHERE order_id=target_order)<>1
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
       'merchantId',merchant_id,'merchantPerson',merchant_person,'customerPerson',o.customer_person_id));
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
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_candidate(bigint,bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_inspected_wallet_refund(subject uuid,target_order bigint,target_item bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.read_inspected_wallet_refund(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.read_inspected_wallet_refund(uuid,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.refund_inspected_wallet_order(subject uuid,target_order bigint,target_item bigint,
  request_key uuid,expected_version text,reason text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
  PERFORM 1 FROM commerce.orders WHERE id=target_order FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT * INTO previous FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order LIMIT 1;
  IF FOUND THEN
    IF previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
      AND previous.evidence_version=expected_version AND previous.reason=reason AND previous.approved_by=actor
    THEN RETURN finance.inspected_wallet_refund_json(target_order,target_item); END IF;
    RETURN '409'::jsonb;
  END IF;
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.refund_inspected_wallet_order(uuid,bigint,bigint,uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.refund_inspected_wallet_order(uuid,bigint,bigint,uuid,text,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.customer_inspected_wallet_refund(subject uuid,target_order bigint,target_item bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
    WHERE o.id=target_order AND l.provider_subject=subject) THEN RETURN '404'::jsonb; END IF;
  RETURN coalesce(finance.inspected_wallet_refund_json(target_order,target_item)
    - ARRAY['requestId','reason','evidenceVersion','holdEntryId','settlementEntryId','walletMinor','cashMinor','merchantMinor','platformMinor'],'404'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION finance.merchant_inspected_wallet_refund(subject uuid,target_order bigint,target_item bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION finance.customer_inspected_wallet_refund(uuid,bigint,bigint),
  finance.merchant_inspected_wallet_refund(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.customer_inspected_wallet_refund(uuid,bigint,bigint),
  finance.merchant_inspected_wallet_refund(uuid,bigint,bigint) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves immutable refund evidence.
