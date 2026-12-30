-- +goose Up
ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check,
 ADD CONSTRAINT journal_entries_reference_type_check CHECK(reference_type IN (
 'topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
 'payout_hold','payout_release','payout_settle','captain_earn','order_refund',
 'period_adjustment','captain_tip','order_item_release','gift_credit_issue','gift_credit_redeem','gift_credit_refund',
 'platform_offer_settle','platform_offer_refund'));


-- +goose StatementBegin
CREATE FUNCTION finance.platform_offer_posting_evidence(entry bigint,merchant bigint,curr text,amount bigint,reverse boolean) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM finance.journal_entries j WHERE j.id=entry AND j.currency=curr AND j.amount_minor=amount
 AND j.reference_type=CASE WHEN reverse THEN 'platform_offer_refund' ELSE 'platform_offer_settle' END
 AND (SELECT count(*) FROM finance.postings WHERE entry_id=entry)=2
 AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
  WHERE p.entry_id=entry AND a.owner_type='merchant' AND a.owner_id=merchant AND a.account_kind='available'
  AND a.currency=curr AND p.amount_minor=CASE WHEN reverse THEN -amount ELSE amount END)
 AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
  WHERE p.entry_id=entry AND a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='expense'
  AND a.currency=curr AND p.amount_minor=CASE WHEN reverse THEN amount ELSE -amount END));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_offer_posting_evidence(entry bigint,merchant bigint,curr text,amount bigint,reverse boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.base_order_settlement_postings_evidence(target_order bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH basis AS (
   SELECT o.id,o.currency,eco.total_minor,e.id AS entry_id,e.settled_commission_bps AS bps,
     t.wallet_minor AS wallet_minor,
     t.cash_minor AS cash_minor
   FROM commerce.orders o JOIN commerce.effective_order_economics eco ON eco.order_id=o.id JOIN finance.journal_entries e ON e.idempotency_key='order_settle:'||o.id::text
     AND e.reference_type='order_settle' AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=eco.total_minor
   JOIN finance.order_commission_terms terms ON terms.order_id=o.id AND terms.commission_bps=e.settled_commission_bps
   LEFT JOIN LATERAL finance.effective_order_tender(o.id) t ON true
   WHERE o.id=target_order
     AND e.settled_commission_bps BETWEEN 0 AND 5000

 ), expected AS (
   SELECT *,trunc(total_minor::numeric*bps/10000)::bigint AS fee FROM basis
   WHERE wallet_minor::numeric+cash_minor=total_minor AND wallet_minor>=0 AND cash_minor>=0
 )
 SELECT EXISTS (
   SELECT FROM expected e WHERE
     (SELECT count(*) FROM finance.postings WHERE entry_id=e.entry_id)=
       1+CASE WHEN e.wallet_minor>0 THEN 1 ELSE 0 END
        +CASE WHEN e.fee>0 THEN 1 ELSE 0 END+CASE WHEN e.cash_minor>0 THEN 1 ELSE 0 END
     AND (e.wallet_minor=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.wallet_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=e.currency))
     AND (e.cash_minor=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.cash_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=e.currency))
     AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=e.total_minor-e.fee AND a.owner_type='merchant'
       AND a.account_kind='available' AND a.currency=e.currency
       AND a.owner_id=(SELECT merchant_id FROM finance.order_beneficiaries WHERE order_id=e.id))
     AND (e.fee=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=e.fee AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='revenue' AND a.currency=e.currency))
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.base_order_settlement_postings_evidence(target_order bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_settlement_postings_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT finance.base_order_settlement_postings_evidence(target_order)
 AND NOT EXISTS(SELECT FROM finance.platform_offer_allocations a WHERE a.order_id=target_order
  AND (SELECT discount_minor FROM commerce.effective_order_economics WHERE order_id=a.order_id)>0
  AND NOT finance.platform_offer_posting_evidence(
   (SELECT id FROM finance.journal_entries WHERE idempotency_key='platform_offer_settle:'||target_order::text
    AND reference_id=target_order),a.merchant_id,a.currency,(SELECT discount_minor FROM commerce.effective_order_economics WHERE order_id=a.order_id),false));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_settlement_postings_evidence(target_order bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.settle_order_base(subject uuid,target_store bigint,target_order bigint,commission_bps integer) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    ord commerce.orders%ROWTYPE;
    owner_merchant bigint;
    is_op boolean;
    idem_key text;
    existing_id bigint;
    existing_bps integer;
    fee bigint;
    merchant_net bigint;
    escrow_acc bigint;
    merch_acc bigint;
    rev_acc bigint;
    new_entry_id bigint;
    payment_source text;
    cash_acc bigint;
    wallet_minor bigint;
    cash_minor bigint;
    effective_total bigint;
BEGIN
    IF commission_bps IS NULL OR commission_bps < 0 OR commission_bps > 5000 THEN
        RETURN -3;
    END IF;

    SELECT o.* INTO ord
    FROM commerce.orders o
    WHERE o.id = target_order AND o.store_id = target_store
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT b.merchant_id INTO owner_merchant
    FROM finance.order_beneficiaries b JOIN merchants.merchants m ON m.id=b.merchant_id
    WHERE b.order_id=target_order FOR SHARE OF m;
    IF NOT FOUND THEN RETURN 0; END IF;

    PERFORM 1 FROM identity.identity_links l
    JOIN operators.operators op ON op.person_id = l.person_id
    WHERE l.provider_subject = subject AND op.state = 'active'
    FOR SHARE OF l, op;
    is_op := FOUND;

    IF NOT is_op THEN
        PERFORM 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id = target_store AND l.provider_subject = subject
        FOR SHARE OF so, m, l, g;
        IF NOT FOUND THEN RETURN 0; END IF;
    END IF;

    idem_key := 'order_settle:' || target_order::text;
    SELECT id, settled_commission_bps INTO existing_id, existing_bps
    FROM finance.journal_entries WHERE idempotency_key = idem_key;
    IF FOUND THEN
        -- Legacy postings do not prove the exact requested rate; never infer it.
        IF existing_bps IS DISTINCT FROM commission_bps THEN RETURN -1; END IF;
        RETURN existing_id;
    END IF;

    payment_source := finance.order_payment_source(target_order);
    IF payment_source IS NULL OR ord.status <> 'completed' OR
       NOT EXISTS (SELECT FROM finance.order_commission_terms t
                   WHERE t.order_id=target_order AND t.commission_bps=settle_order_base.commission_bps)
    THEN RETURN -1; END IF;

    SELECT total_minor INTO effective_total FROM commerce.effective_order_economics WHERE order_id=target_order;
    fee := trunc((effective_total::numeric * commission_bps::numeric) / 10000)::bigint;
    merchant_net := effective_total - fee;

    IF payment_source='mixed' THEN
        SELECT s.wallet_minor,s.cash_minor INTO wallet_minor,cash_minor
          FROM finance.effective_order_tender(target_order) s;
        escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
        cash_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    ELSIF payment_source='cash' THEN
        escrow_acc := finance.ensure_account('platform', 0, 'clearing', ord.currency);
    ELSE
        escrow_acc := finance.ensure_account('platform', 0, 'escrow', ord.currency);
    END IF;
    merch_acc := finance.ensure_account('merchant', owner_merchant, 'available', ord.currency);
    IF fee > 0 THEN
        rev_acc := finance.ensure_account('platform', 0, 'revenue', ord.currency);
    END IF;

    PERFORM id FROM finance.accounts WHERE id = ANY(ARRAY[escrow_acc, cash_acc, merch_acc, rev_acc]) ORDER BY id FOR UPDATE;

    new_entry_id := finance.next_entry(idem_key, 'order_settle', target_order, ord.currency, effective_total);
    -- The receipt and its exact input are committed with the same postings.
    UPDATE finance.journal_entries SET settled_commission_bps = commission_bps
    WHERE id = new_entry_id;
    IF payment_source='mixed' THEN
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, escrow_acc, -wallet_minor),
            (new_entry_id, cash_acc, -cash_minor),
            (new_entry_id, merch_acc, merchant_net);
    ELSE
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, escrow_acc, -effective_total),
            (new_entry_id, merch_acc, merchant_net);
    END IF;
    IF fee > 0 THEN
        INSERT INTO finance.postings (entry_id, account_id, amount_minor) VALUES
            (new_entry_id, rev_acc, fee);
        UPDATE finance.accounts SET balance_minor = balance_minor + fee WHERE id = rev_acc;
    END IF;

    IF payment_source='mixed' THEN
        UPDATE finance.accounts SET balance_minor=balance_minor-wallet_minor WHERE id=escrow_acc;
        UPDATE finance.accounts SET balance_minor=balance_minor-cash_minor WHERE id=cash_acc;
    ELSE
        UPDATE finance.accounts SET balance_minor = balance_minor - effective_total WHERE id = escrow_acc;
    END IF;
    UPDATE finance.accounts SET balance_minor = balance_minor + merchant_net WHERE id = merch_acc;

    RETURN new_entry_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.settle_order_base(subject uuid,target_store bigint,target_order bigint,commission_bps integer) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.settle_completed_order(subject uuid,target_store bigint,target_order bigint,commission_bps integer) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE a finance.platform_offer_allocations%ROWTYPE; result bigint; entry bigint; expense bigint; merch bigint; funding bigint;
BEGIN
 SELECT * INTO a FROM finance.platform_offer_allocations WHERE order_id=target_order;
 IF NOT FOUND THEN RETURN finance.settle_order_base(subject,target_store,target_order,commission_bps); END IF;
 SELECT discount_minor INTO funding FROM commerce.effective_order_economics WHERE order_id=target_order;
 IF funding IS NULL OR funding<0 OR funding>a.amount_minor THEN RETURN -1; END IF;
 IF finance.platform_offer_operator(subject) IS NULL AND finance.platform_offer_owner(subject,target_store) IS NULL THEN RETURN 0; END IF;
 IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=target_order AND store_id=target_store AND currency=a.currency)
 THEN RETURN 0; END IF;
 expense:=finance.ensure_account('platform',0,'expense',a.currency);
 merch:=finance.ensure_account('merchant',a.merchant_id,'available',a.currency);
 -- All platform-funded settlement and refund operations take the expense lock first.
 PERFORM id FROM finance.accounts WHERE id=expense FOR UPDATE;
 result:=finance.settle_order_base(subject,target_store,target_order,commission_bps);
 IF result<=0 OR funding=0 THEN RETURN result; END IF;
 SELECT id INTO entry FROM finance.journal_entries WHERE idempotency_key='platform_offer_settle:'||target_order::text;
 IF FOUND THEN
  IF NOT finance.platform_offer_posting_evidence(entry,a.merchant_id,a.currency,(SELECT discount_minor FROM commerce.effective_order_economics WHERE order_id=a.order_id),false)
  THEN RAISE EXCEPTION 'Invalid platform settlement evidence' USING ERRCODE='23514'; END IF;
  RETURN result;
 END IF;
 PERFORM id FROM finance.accounts WHERE id=merch FOR UPDATE;
 IF (SELECT balance_minor::numeric+funding FROM finance.accounts WHERE id=merch)>9007199254740991
 THEN RAISE EXCEPTION 'Platform settlement exceeds balance limit' USING ERRCODE='23514'; END IF;
 entry:=finance.next_entry('platform_offer_settle:'||target_order::text,'platform_offer_settle',target_order,a.currency,funding);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,expense,-funding),(entry,merch,funding);
 UPDATE finance.accounts SET balance_minor=balance_minor-funding WHERE id=expense;
 UPDATE finance.accounts SET balance_minor=balance_minor+funding WHERE id=merch;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.settle_completed_order(subject uuid,target_store bigint,target_order bigint,commission_bps integer) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.settle_completed_order(subject uuid,target_store bigint,target_order bigint,commission_bps integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.platform_refund_share(target_order bigint,target_item bigint,amount bigint,partial boolean) RETURNS bigint
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE funding bigint; total bigint; gross numeric; prior numeric; boundary bigint;
BEGIN
 SELECT e.discount_minor,e.total_minor INTO funding,total FROM commerce.effective_order_economics e WHERE e.order_id=target_order;
 SELECT sum(line_total_minor::numeric),coalesce(sum(line_total_minor::numeric) FILTER(WHERE item_id<target_item),0)
 INTO gross,prior FROM commerce.effective_order_items WHERE order_id=target_order;
 IF funding IS NULL OR total IS NULL OR total<=0 OR gross IS NULL OR gross<=0 OR amount<=0 THEN RETURN NULL; END IF;
 boundary:=CASE WHEN partial THEN div(total::numeric*prior,gross)::bigint ELSE 0 END;
 IF boundary+amount>total THEN RETURN NULL; END IF;
 RETURN (div(funding::numeric*(boundary+amount),total::numeric)-div(funding::numeric*boundary,total::numeric))::bigint;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_refund_share(target_order bigint,target_item bigint,amount bigint,partial boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.platform_refund_preview(result jsonb,target_order bigint,target_item bigint,partial boolean) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN jsonb_typeof(result)='object' THEN result||jsonb_build_object('fundingReversalMinor',
  finance.platform_refund_share(target_order,target_item,(result->>'amountMinor')::bigint,partial)) ELSE result END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.platform_refund_preview(result jsonb,target_order bigint,target_item bigint,partial boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.base_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=target_order AND discount_type='buy_x_get_y')
  OR EXISTS(SELECT FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
  THEN finance.platform_refund_preview(finance.adjusted_wallet_refund_candidate(target_order,target_item,false),target_order,target_item,false)
  ELSE finance.unadjusted_inspected_wallet_refund_candidate(target_order,target_item) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.base_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=target_order)
 THEN finance.platform_refund_preview(finance.adjusted_wallet_refund_candidate(target_order,target_item,false),target_order,target_item,false)
 ELSE finance.base_inspected_wallet_refund_candidate(target_order,target_item) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint,target_item bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION finance.base_partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=target_order AND discount_type='buy_x_get_y')
  OR EXISTS(SELECT FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
  THEN finance.platform_refund_preview(finance.adjusted_wallet_refund_candidate(target_order,target_item,true),target_order,target_item,true)
  ELSE finance.unadjusted_partial_inspected_wallet_refund_candidate(target_order,target_item) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.base_partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=target_order)
 THEN finance.platform_refund_preview(finance.adjusted_wallet_refund_candidate(target_order,target_item,true),target_order,target_item,true)
 ELSE finance.base_partial_inspected_wallet_refund_candidate(target_order,target_item) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.reverse_platform_offer_refund(target_order bigint,target_item bigint,request_key uuid) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE a finance.platform_offer_allocations%ROWTYPE; r finance.inspected_wallet_refunds%ROWTYPE;
 gross numeric; prior_gross numeric; total bigint; offset_minor bigint; share bigint; expense bigint; merch bigint; entry bigint;
BEGIN
 SELECT * INTO a FROM finance.platform_offer_allocations WHERE order_id=target_order;
 IF NOT FOUND THEN RETURN; END IF;
 SELECT * INTO r FROM finance.inspected_wallet_refunds WHERE order_id=target_order AND item_id=target_item AND request_id=request_key;
 IF NOT FOUND THEN RAISE EXCEPTION 'Refund evidence changed' USING ERRCODE='BT011'; END IF;
 IF EXISTS(SELECT FROM finance.platform_offer_refunds WHERE refund_entry_id=r.refund_entry_id) THEN
  IF NOT EXISTS(SELECT FROM finance.platform_offer_refunds f WHERE f.refund_entry_id=r.refund_entry_id
    AND f.order_id=target_order AND f.amount_minor=finance.platform_refund_share(target_order,target_item,r.amount_minor,r.reason='partial_return_verified')
    AND (f.amount_minor=0 OR finance.platform_offer_posting_evidence(f.funding_entry_id,a.merchant_id,a.currency,f.amount_minor,true)))
  THEN RAISE EXCEPTION 'Invalid platform refund evidence' USING ERRCODE='BT011'; END IF;
  RETURN;
 END IF;
 share:=finance.platform_refund_share(target_order,target_item,r.amount_minor,r.reason='partial_return_verified');
 IF share IS NULL OR share<0 THEN RAISE EXCEPTION 'Invalid platform refund share' USING ERRCODE='BT011'; END IF;
 IF share>0 THEN
  expense:=finance.ensure_account('platform',0,'expense',a.currency);
  merch:=finance.ensure_account('merchant',a.merchant_id,'available',a.currency);
  PERFORM id FROM finance.accounts WHERE id IN(expense,merch) ORDER BY id FOR UPDATE;
  IF (SELECT balance_minor FROM finance.accounts WHERE id=merch)<share
  THEN RAISE EXCEPTION 'Platform refund requires financial review' USING ERRCODE='BT011'; END IF;
  entry:=finance.next_entry('platform_offer_refund:'||r.refund_entry_id::text,'platform_offer_refund',target_order,a.currency,share);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,merch,-share),(entry,expense,share);
  UPDATE finance.accounts SET balance_minor=balance_minor-share WHERE id=merch;
  UPDATE finance.accounts SET balance_minor=balance_minor+share WHERE id=expense;
 END IF;
 INSERT INTO finance.platform_offer_refunds(refund_entry_id,order_id,amount_minor,funding_entry_id)
 VALUES(r.refund_entry_id,target_order,share,entry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.reverse_platform_offer_refund(target_order bigint,target_item bigint,request_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.refund_inspected_wallet_base(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) RETURNS jsonb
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
  SELECT * INTO previous FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR order_id=target_order LIMIT 1;
  IF FOUND THEN
    IF previous.reason='full_return_verified' AND previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
      AND previous.evidence_version=expected_version AND previous.reason=reason AND previous.approved_by=actor
    THEN RETURN finance.inspected_wallet_refund_json(target_order,target_item); END IF;
    RETURN '409'::jsonb;
  END IF;
  -- Settlement credits the Store owner. Serialize any ownership or Person
  -- changes with the new posting, using the same mapping as settlement.
  PERFORM 1 FROM finance.order_beneficiaries b
    JOIN merchants.merchants m ON m.id=b.merchant_id
    WHERE b.order_id=target_order FOR SHARE OF m;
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
REVOKE ALL ON FUNCTION finance.refund_inspected_wallet_base(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.refund_inspected_wallet_order(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb; curr text; expense bigint;
BEGIN
 SELECT currency INTO curr FROM finance.platform_offer_allocations WHERE order_id=target_order;
 IF FOUND THEN
  IF finance.synthetic_refund_approver(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
  expense:=finance.ensure_account('platform',0,'expense',curr);
  PERFORM id FROM finance.accounts WHERE id=expense FOR UPDATE;
 END IF;
 result:=finance.refund_inspected_wallet_base(subject,target_order,target_item,request_key,expected_version,reason);
 IF jsonb_typeof(result)='object' AND curr IS NOT NULL THEN
  PERFORM finance.reverse_platform_offer_refund(target_order,target_item,request_key);
  result:=finance.inspected_wallet_refund_json(target_order,target_item);
 END IF;
 RETURN result;
EXCEPTION WHEN SQLSTATE 'BT011' THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.refund_inspected_wallet_order(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.refund_inspected_wallet_order(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION finance.refund_partial_inspected_wallet_base(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) RETURNS jsonb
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
    OR reason IS DISTINCT FROM 'partial_return_verified' THEN RETURN '400'::jsonb; END IF;
  -- Global request identity fences reuse across orders, including concurrent requests.
  PERFORM pg_advisory_xact_lock(hashtextextended('finance:inspected-refund:'||request_key::text,0));
  PERFORM 1 FROM commerce.refund_order_facts WHERE id=target_order FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF EXISTS (SELECT FROM finance.inspected_wallet_refunds r WHERE (r.request_id=request_key OR r.order_id=target_order) AND r.reason='full_return_verified')
  THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO previous FROM finance.inspected_wallet_refunds WHERE request_id=request_key OR (order_id=target_order AND item_id=target_item) LIMIT 1;
  IF FOUND THEN
    IF previous.reason='partial_return_verified' AND previous.order_id=target_order AND previous.item_id=target_item AND previous.request_id=request_key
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
  INSERT INTO finance.inspected_wallet_refunds(order_id,item_id,request_id,evidence_version,reason,approved_by,
    hold_entry_id,settlement_entry_id,refund_entry_id,currency,sold_quantity,returned_quantity,amount_minor,merchant_minor,platform_minor)
    VALUES(target_order,target_item,request_key,expected_version,reason,actor,(candidate->>'holdEntryId')::bigint,
      (candidate->>'settlementEntryId')::bigint,entry,curr,(candidate->>'soldQuantity')::integer,
      (candidate->>'returnedQuantity')::integer,amount,net,fee);
  RETURN finance.partial_inspected_wallet_refund_json(target_order,target_item);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.refund_partial_inspected_wallet_base(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb; curr text; expense bigint;
BEGIN
 SELECT currency INTO curr FROM finance.platform_offer_allocations WHERE order_id=target_order;
 IF FOUND THEN
  IF finance.synthetic_refund_approver(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
  expense:=finance.ensure_account('platform',0,'expense',curr);
  PERFORM id FROM finance.accounts WHERE id=expense FOR UPDATE;
 END IF;
 result:=finance.refund_partial_inspected_wallet_base(subject,target_order,target_item,request_key,expected_version,reason);
 IF jsonb_typeof(result)='object' AND curr IS NOT NULL THEN
  PERFORM finance.reverse_platform_offer_refund(target_order,target_item,request_key);
  result:=finance.partial_inspected_wallet_refund_json(target_order,target_item);
 END IF;
 RETURN result;
EXCEPTION WHEN SQLSTATE 'BT011' THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid,target_order bigint,target_item bigint,request_key uuid,expected_version text,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.inspected_wallet_refund_json(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
  SELECT jsonb_build_object('status','recorded','requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  || CASE WHEN EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=r.order_id)
     THEN jsonb_build_object('fundingReversalMinor',(SELECT amount_minor FROM finance.platform_offer_refunds WHERE refund_entry_id=r.refund_entry_id))
     ELSE '{}'::jsonb END
  FROM finance.inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item AND r.reason='full_return_verified';
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_json(target_order bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.partial_inspected_wallet_refund_json(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
  SELECT jsonb_build_object('status','recorded','soldQuantity',r.sold_quantity,'returnedQuantity',r.returned_quantity,'requestId',r.request_id,'orderId',r.order_id,
    'itemId',r.item_id,'currency',r.currency,'amountMinor',r.amount_minor,
    'walletMinor',r.amount_minor,'cashMinor',0,'merchantMinor',r.merchant_minor,'platformMinor',r.platform_minor,'holdEntryId',r.hold_entry_id,
    'settlementEntryId',r.settlement_entry_id,'refundEntryId',r.refund_entry_id,
    'evidenceVersion',r.evidence_version,'reason',r.reason,'recordedAt',r.recorded_at)
  || CASE WHEN EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=r.order_id)
     THEN jsonb_build_object('fundingReversalMinor',(SELECT amount_minor FROM finance.platform_offer_refunds WHERE refund_entry_id=r.refund_entry_id))
     ELSE '{}'::jsonb END
  FROM finance.inspected_wallet_refunds r WHERE r.order_id=target_order AND r.item_id=target_item AND r.reason='partial_return_verified';
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_json(target_order bigint, target_item bigint) FROM PUBLIC;
