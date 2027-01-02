-- +goose Up
-- Store collection is an explicit, cash-only synthetic agreement.
ALTER TABLE finance.store_agreement_versions DROP CONSTRAINT store_agreement_versions_collector_check;
ALTER TABLE finance.store_agreement_versions ADD CONSTRAINT store_agreement_versions_collector_check
 CHECK (collector='platform' OR (collector='store' AND payment_mode='cash' AND scope='synthetic_preview'));

ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check CHECK
 (reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
 'payout_hold','payout_release','payout_settle','captain_earn','order_refund','period_adjustment','captain_tip','order_item_release',
 'gift_credit_issue','gift_credit_redeem','gift_credit_refund','platform_offer_settle','platform_offer_refund',
 'shopping_payment','shopping_refund','shopping_settle','parcel_payment','parcel_refund','parcel_settle','pickup_cash_commission'));

CREATE TABLE finance.store_pickup_cash_receipts (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 request_id uuid NOT NULL UNIQUE,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 amount_minor bigint NOT NULL CHECK(amount_minor>0),
 commission_minor bigint NOT NULL CHECK(commission_minor BETWEEN 0 AND amount_minor),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 entry_id bigint UNIQUE REFERENCES finance.journal_entries(id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- +goose StatementBegin
CREATE FUNCTION finance.record_store_pickup_cash(subject uuid, target_store bigint, target_order bigint, request_key uuid) RETURNS bigint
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
 IF o.handover_method IS DISTINCT FROM 'pickup' OR o.status<>'ready' OR o.total_minor<=0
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
