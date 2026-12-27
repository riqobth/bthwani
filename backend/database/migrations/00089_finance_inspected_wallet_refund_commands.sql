-- +goose Up
SET LOCAL check_function_bodies = off;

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
