-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.record_store_pickup_cash(subject uuid, target_store bigint, target_order bigint, request_key uuid) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; merchant bigint; o commerce.orders%ROWTYPE; receipt finance.store_pickup_cash_receipts%ROWTYPE;
 fee bigint; clearing bigint; revenue bigint; entry bigint;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN -2; END IF;
 actor:=commerce.store_order_actor(subject,target_store);
 IF actor IS NULL THEN RETURN 0; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target_order AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 SELECT merchant_id INTO merchant FROM finance.order_beneficiaries WHERE order_id=target_order;
 IF NOT FOUND THEN RETURN -1; END IF;
 SELECT * INTO receipt FROM finance.store_pickup_cash_receipts WHERE order_id=target_order;
 IF FOUND THEN
  IF receipt.request_id=request_key AND receipt.actor_id=actor THEN RETURN target_order; END IF;
  RETURN -1;
 END IF;
 IF o.handover_method IS DISTINCT FROM 'pickup' OR o.status<>'completed' OR o.total_minor<=0
  OR NOT EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=o.id AND t.mode='cash')
  OR NOT EXISTS (SELECT FROM finance.order_commission_terms t JOIN finance.store_agreement_versions v
   ON v.id=t.agreement_version_id WHERE t.order_id=o.id AND v.store_id=o.store_id
    AND v.currency=o.currency AND v.collector='store' AND v.payment_mode='cash'
    AND v.scope='synthetic_preview' AND v.commission_bps=t.commission_bps)
  OR EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key IN
    ('order_settle:'||o.id::text,'order_release:'||o.id::text))
 THEN RETURN -1; END IF;
 SELECT trunc(o.total_minor::numeric*commission_bps/10000)::bigint INTO fee
 FROM finance.order_commission_terms WHERE order_id=o.id;
 IF fee>0 THEN
  clearing:=finance.ensure_account('merchant',merchant,'clearing',o.currency);
  revenue:=finance.ensure_account('platform',0,'revenue',o.currency);
  PERFORM id FROM finance.accounts WHERE id IN (clearing,revenue) ORDER BY id FOR UPDATE;
  entry:=finance.next_entry('pickup_cash_commission:'||o.id::text,'pickup_cash_commission',o.id,o.currency,fee);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-fee),(entry,revenue,fee);
  UPDATE finance.accounts SET balance_minor=balance_minor-fee WHERE id=clearing;
  UPDATE finance.accounts SET balance_minor=balance_minor+fee WHERE id=revenue;
 END IF;
 INSERT INTO finance.store_pickup_cash_receipts(order_id,request_id,actor_id,merchant_id,amount_minor,commission_minor,currency,entry_id)
 VALUES(o.id,request_key,actor,merchant,o.total_minor,fee,o.currency,entry);
 RETURN o.id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.record_store_pickup_cash(subject uuid, target_store bigint, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.record_store_pickup_cash(subject uuid, target_store bigint, target_order bigint, request_key uuid) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_acceptance_ready(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((
  SELECT CASE WHEN o.total_minor=0 THEN o.handover_method='pickup'
   WHEN EXISTS(SELECT FROM finance.order_tenders t WHERE t.order_id=o.id)
    THEN finance.platform_cash_selected(o.id) OR EXISTS (
     SELECT FROM finance.order_tenders ot JOIN finance.store_agreement_versions pv ON pv.id=t.agreement_version_id
     WHERE ot.order_id=o.id AND ot.mode='cash' AND o.handover_method='pickup'
      AND pv.collector='store' AND pv.payment_mode='cash' AND pv.scope='synthetic_preview'
      AND pv.store_id=o.store_id AND pv.currency=o.currency)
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
