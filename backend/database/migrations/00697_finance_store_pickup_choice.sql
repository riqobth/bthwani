-- +goose Up
ALTER TABLE finance.store_agreement_versions DROP CONSTRAINT store_agreement_versions_collector_check;
ALTER TABLE finance.store_agreement_versions ADD CONSTRAINT store_agreement_versions_collector_check
 CHECK (collector='platform' OR (collector='store' AND payment_mode IN ('cash','choice') AND scope='synthetic_preview'));
ALTER TABLE finance.store_pickup_cash_receipts ADD COLUMN wallet_minor bigint NOT NULL DEFAULT 0
 CHECK (wallet_minor>=0 AND wallet_minor<amount_minor);
ALTER TABLE finance.store_pickup_cash_receipts ADD COLUMN wallet_entry_id bigint UNIQUE REFERENCES finance.journal_entries(id);


ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check CHECK
 (reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
 'payout_hold','payout_release','payout_settle','captain_earn','order_refund','period_adjustment','captain_tip','order_item_release',
 'gift_credit_issue','gift_credit_redeem','gift_credit_refund','platform_offer_settle','platform_offer_refund',
 'shopping_payment','shopping_refund','shopping_settle','parcel_payment','parcel_refund','parcel_settle',
 'pickup_cash_commission','pickup_commission_remittance','pickup_wallet_settle'));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) RETURNS text
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN curr IS NULL OR curr !~ '^[A-Z]{3}$' OR NOT EXISTS (
   SELECT FROM merchants.published_stores WHERE id=target_store) THEN NULL
 ELSE coalesce((SELECT CASE WHEN v.collector='store' AND a.payment_mode='cash' THEN 'pickup_cash'
   WHEN v.collector='store' AND a.payment_mode='choice' THEN 'pickup_choice'
   ELSE a.payment_mode END FROM finance.checkout_agreement_at(target_store,curr,statement_timestamp()) a
   LEFT JOIN finance.store_agreement_versions v ON v.id=a.version_id),'agreement_gap') END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_acceptance_ready(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((
  SELECT CASE WHEN o.total_minor=0 THEN o.handover_method='pickup'
   WHEN EXISTS(SELECT FROM finance.order_tenders t WHERE t.order_id=o.id)
    THEN finance.platform_cash_selected(o.id) OR EXISTS (
     SELECT FROM finance.order_tenders ot JOIN finance.store_agreement_versions pv ON pv.id=t.agreement_version_id
     WHERE ot.order_id=o.id AND o.handover_method='pickup'
      AND pv.collector='store' AND finance.agreement_allows_tender(pv.payment_mode,ot.mode)
      AND (ot.mode='cash' OR (ot.mode='mixed' AND finance.mixed_wallet_held(o.id))) AND pv.scope='synthetic_preview'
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.record_store_pickup_cash(subject uuid, target_store bigint, target_order bigint, request_key uuid) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; merchant bigint; o commerce.orders%ROWTYPE; receipt finance.store_pickup_cash_receipts%ROWTYPE;
 fee bigint; clearing bigint; revenue bigint; entry bigint; wallet bigint:=0; wallet_entry bigint;
 escrow bigint; available bigint;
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
 IF EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=o.id) OR o.handover_method IS DISTINCT FROM 'pickup' OR o.status<>'completed' OR o.total_minor<=0
  OR NOT EXISTS (SELECT FROM finance.order_tenders t WHERE t.order_id=o.id AND t.mode IN ('cash','mixed'))
  OR NOT EXISTS (SELECT FROM finance.order_commission_terms t JOIN finance.store_agreement_versions v
   ON v.id=t.agreement_version_id WHERE t.order_id=o.id AND v.store_id=o.store_id
    AND v.currency=o.currency AND v.collector='store' AND finance.agreement_allows_tender(v.payment_mode,(SELECT mode FROM finance.order_tenders WHERE order_id=o.id))
    AND v.scope='synthetic_preview' AND v.commission_bps=t.commission_bps)
  OR EXISTS(SELECT FROM finance.journal_entries WHERE idempotency_key IN
    ('order_settle:'||o.id::text,'order_release:'||o.id::text))
 THEN RETURN -1; END IF;
 SELECT trunc(o.total_minor::numeric*commission_bps/10000)::bigint INTO fee
 FROM finance.order_commission_terms WHERE order_id=o.id;
 IF EXISTS(SELECT FROM finance.order_tenders WHERE order_id=o.id AND mode='mixed') THEN
  SELECT wallet_minor INTO wallet FROM finance.order_tender_splits WHERE order_id=o.id;
  IF wallet IS NULL OR NOT finance.mixed_wallet_held(o.id) THEN RETURN -1; END IF;
  escrow:=finance.ensure_account('platform',0,'escrow',o.currency);
  available:=finance.ensure_account('merchant',merchant,'available',o.currency);
 END IF;
 IF fee>0 THEN
  clearing:=finance.ensure_account('merchant',merchant,'clearing',o.currency);
  revenue:=finance.ensure_account('platform',0,'revenue',o.currency);
 END IF;
 PERFORM id FROM finance.accounts WHERE id=ANY(ARRAY[escrow,available,clearing,revenue]) ORDER BY id FOR UPDATE;
 IF (wallet>0 AND ((SELECT balance_minor FROM finance.accounts WHERE id=escrow)<wallet OR
      (SELECT balance_minor::numeric+wallet FROM finance.accounts WHERE id=available)>9007199254740991))
  OR (fee>0 AND (SELECT balance_minor::numeric+fee FROM finance.accounts WHERE id=revenue)>9007199254740991)
 THEN RETURN -1; END IF;
 IF wallet>0 THEN
  wallet_entry:=finance.next_entry('pickup_wallet_settle:'||o.id::text,'pickup_wallet_settle',o.id,o.currency,wallet);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(wallet_entry,escrow,-wallet),(wallet_entry,available,wallet);
  UPDATE finance.accounts SET balance_minor=balance_minor-wallet WHERE id=escrow;
  UPDATE finance.accounts SET balance_minor=balance_minor+wallet WHERE id=available;
 END IF;
 IF fee>0 THEN
  entry:=finance.next_entry('pickup_cash_commission:'||o.id::text,'pickup_cash_commission',o.id,o.currency,fee);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-fee),(entry,revenue,fee);
  UPDATE finance.accounts SET balance_minor=balance_minor-fee WHERE id=clearing;
  UPDATE finance.accounts SET balance_minor=balance_minor+fee WHERE id=revenue;
 END IF;
 INSERT INTO finance.store_pickup_cash_receipts(order_id,request_id,actor_id,merchant_id,amount_minor,commission_minor,currency,entry_id,wallet_minor,wallet_entry_id)
 VALUES(o.id,request_key,actor,merchant,o.total_minor,fee,o.currency,entry,wallet,wallet_entry);
 RETURN o.id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.record_store_pickup_cash(subject uuid, target_store bigint, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.record_store_pickup_cash(subject uuid, target_store bigint, target_order bigint, request_key uuid) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.mixed_wallet_held(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT finance.mixed_wallet_hold_evidence(target_order) AND NOT EXISTS (
  SELECT FROM finance.journal_entries WHERE idempotency_key IN
   ('order_release:'||target_order::text,'order_settle:'||target_order::text,'pickup_wallet_settle:'||target_order::text));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.mixed_wallet_held(target_order bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION finance.pickup_wallet_settlement_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM finance.store_pickup_cash_receipts r
 JOIN finance.journal_entries j ON j.id=r.wallet_entry_id
 WHERE r.order_id=target_order AND r.wallet_minor>0 AND j.idempotency_key='pickup_wallet_settle:'||target_order::text
  AND j.reference_type='pickup_wallet_settle' AND j.reference_id=r.order_id AND j.amount_minor=r.wallet_minor
  AND j.currency=r.currency AND (SELECT count(*) FROM finance.postings WHERE entry_id=j.id)=2
  AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=j.id AND a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='escrow'
    AND a.currency=r.currency AND p.amount_minor=-r.wallet_minor)
  AND EXISTS(SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=j.id AND a.owner_type='merchant' AND a.owner_id=r.merchant_id AND a.account_kind='available'
    AND a.currency=r.currency AND p.amount_minor=r.wallet_minor));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.pickup_wallet_settlement_evidence(target_order bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s record; state text;
BEGIN
  IF target_store IS NULL THEN
    IF NOT EXISTS (SELECT FROM commerce.customer_orders o WHERE o.provider_subject=subject AND o.id=target_order)
      AND NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators op
        ON op.person_id=l.person_id AND op.state='active' WHERE l.provider_subject=subject)
    THEN RETURN NULL; END IF;
  ELSE
    IF NOT EXISTS (SELECT FROM commerce.store_orders o WHERE o.provider_subject=subject
      AND o.id=target_order AND o.store_id=target_store) THEN RETURN NULL; END IF;
  END IF;
  SELECT * INTO s FROM finance.effective_order_tender(target_order) WHERE mode='mixed';
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text) THEN
    IF NOT finance.mixed_wallet_release_evidence(target_order) OR EXISTS (
      SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text
    ) THEN RAISE EXCEPTION 'Invalid mixed release evidence' USING ERRCODE='23514'; END IF;
    state:='released';
  ELSIF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text) THEN
    IF NOT finance.has_verified_order_payment(target_order) THEN
      RAISE EXCEPTION 'Invalid mixed settlement evidence' USING ERRCODE='23514'; END IF;
    state:='settled';
  ELSIF EXISTS (SELECT FROM finance.store_pickup_cash_receipts r WHERE r.order_id=target_order AND r.wallet_minor=s.wallet_minor
    AND r.wallet_entry_id IS NOT NULL AND finance.pickup_wallet_settlement_evidence(target_order) AND EXISTS(SELECT FROM finance.journal_entries j
      WHERE j.id=r.wallet_entry_id AND j.idempotency_key='pickup_wallet_settle:'||target_order::text
        AND j.reference_type='pickup_wallet_settle' AND j.amount_minor=s.wallet_minor AND j.currency=(SELECT currency FROM commerce.orders WHERE id=target_order))) THEN state:='settled';
  ELSIF EXISTS (SELECT FROM finance.cod_custody WHERE order_id=target_order) THEN
    IF finance.order_payment_source(target_order) IS DISTINCT FROM 'mixed' THEN
      RAISE EXCEPTION 'Invalid mixed cash evidence' USING ERRCODE='23514'; END IF;
    state:='cash_collected';
  ELSIF finance.mixed_wallet_held(target_order) THEN state:='wallet_held';
  ELSIF EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text) THEN
    RAISE EXCEPTION 'Invalid mixed payment evidence' USING ERRCODE='23514';
  ELSE state:='unpaid'; END IF;
  RETURN jsonb_build_object('walletMinor',s.wallet_minor,'cashMinor',s.cash_minor,'currency',(SELECT currency FROM commerce.orders WHERE id=target_order),'state',state);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) FROM PUBLIC;
