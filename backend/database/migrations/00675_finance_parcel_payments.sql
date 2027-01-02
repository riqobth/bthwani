-- +goose Up
CREATE TABLE finance.parcel_payment_policies (
 revision bigint PRIMARY KEY CHECK (revision>0),
 captain_bps integer NOT NULL CHECK (captain_bps BETWEEN 1 AND 10000),
 scope text NOT NULL CHECK (scope='synthetic_preview'),
 published_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.parcel_payments (
 parcel_id bigint PRIMARY KEY REFERENCES logistics.parcel_requests(id),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 quote_revision bigint NOT NULL,
 policy_revision bigint NOT NULL REFERENCES finance.parcel_payment_policies(revision),
 currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
 amount_minor bigint NOT NULL CHECK (amount_minor BETWEEN 0 AND 9007199254740991),
 captain_minor bigint NOT NULL CHECK (captain_minor BETWEEN 0 AND amount_minor),
 entry_id bigint UNIQUE REFERENCES finance.journal_entries(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE finance.parcel_payment_results (
 parcel_id bigint PRIMARY KEY REFERENCES finance.parcel_payments(parcel_id),
 outcome text NOT NULL CHECK (outcome IN ('refunded','settled')),
 captain_id bigint REFERENCES identity.people(id),
 entry_id bigint UNIQUE REFERENCES finance.journal_entries(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK ((outcome='settled')=(captain_id IS NOT NULL))
);
ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check CHECK
 (reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
 'payout_hold','payout_release','payout_settle','captain_earn','order_refund','period_adjustment','captain_tip','order_item_release',
 'gift_credit_issue','gift_credit_redeem','gift_credit_refund','platform_offer_settle','platform_offer_refund',
 'shopping_payment','shopping_refund','shopping_settle','parcel_payment','parcel_refund','parcel_settle'));

-- +goose StatementBegin
CREATE FUNCTION finance.parcel_transfer(parcel bigint, stage text, curr text, amount bigint, source_id bigint, destination_id bigint, revenue_id bigint, revenue_minor bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE entry bigint; balance bigint; dest_balance bigint; revenue_balance bigint;
BEGIN
 IF amount=0 THEN RETURN NULL; END IF;
 IF amount<0 OR revenue_minor<0 OR revenue_minor>amount OR source_id=destination_id THEN
  RAISE EXCEPTION 'Invalid parcel transfer' USING ERRCODE='22023'; END IF;
 PERFORM id FROM finance.accounts WHERE id IN (source_id,destination_id,revenue_id) ORDER BY id FOR UPDATE;
 SELECT balance_minor INTO STRICT balance FROM finance.accounts WHERE id=source_id;
 SELECT balance_minor INTO STRICT dest_balance FROM finance.accounts WHERE id=destination_id;
 IF revenue_id IS NOT NULL THEN
  SELECT balance_minor INTO STRICT revenue_balance FROM finance.accounts WHERE id=revenue_id;
 END IF;
 IF balance<amount THEN RAISE EXCEPTION 'Insufficient parcel balance' USING ERRCODE='PT402'; END IF;
 IF dest_balance::numeric+amount-revenue_minor>9007199254740991 OR
  (revenue_id IS NOT NULL AND revenue_balance::numeric+revenue_minor>9007199254740991) THEN
  RAISE EXCEPTION 'Parcel account limit' USING ERRCODE='PT409'; END IF;
 entry:=finance.next_entry('parcel:'||parcel||':'||stage,'parcel_'||stage,parcel,curr,amount);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,source_id,-amount);
 IF amount>revenue_minor THEN
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,destination_id,amount-revenue_minor);
 END IF;
 IF revenue_minor>0 THEN
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,revenue_id,revenue_minor);
  UPDATE finance.accounts SET balance_minor=balance_minor+revenue_minor WHERE id=revenue_id;
 END IF;
 UPDATE finance.accounts SET balance_minor=balance_minor-amount WHERE id=source_id;
 UPDATE finance.accounts SET balance_minor=balance_minor+amount-revenue_minor WHERE id=destination_id;
 RETURN entry;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.parcel_transfer(parcel bigint, stage text, curr text, amount bigint, source_id bigint, destination_id bigint, revenue_id bigint, revenue_minor bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.handle_parcel_payment() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE policy finance.parcel_payment_policies; p finance.parcel_payments;
 customer bigint; escrow bigint; captain bigint; revenue bigint; entry bigint; captain_amount bigint;
BEGIN
 IF NEW.quote_approved_revision IS NOT NULL AND
  NEW.quote_approved_revision IS DISTINCT FROM OLD.quote_approved_revision AND
  NOT EXISTS(SELECT FROM finance.parcel_payments WHERE parcel_id=NEW.id) THEN
  IF NEW.status<>'quoted' OR NEW.quote_minor IS NULL OR NEW.quote_currency IS NULL THEN
   RAISE EXCEPTION 'Valid parcel quote required' USING ERRCODE='PT409'; END IF;
  SELECT * INTO policy FROM finance.parcel_payment_policies ORDER BY revision DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'Parcel payment policy unavailable' USING ERRCODE='PT409'; END IF;
  captain_amount:=floor(NEW.quote_minor::numeric*policy.captain_bps/10000)::bigint;
  customer:=finance.ensure_account('customer',NEW.customer_person_id,'available',NEW.quote_currency);
  escrow:=finance.ensure_account('platform',0,'escrow',NEW.quote_currency);
  entry:=finance.parcel_transfer(NEW.id,'payment',NEW.quote_currency,NEW.quote_minor,customer,escrow,NULL,0);
  INSERT INTO finance.parcel_payments(parcel_id,customer_id,quote_revision,policy_revision,currency,amount_minor,captain_minor,entry_id)
   VALUES(NEW.id,NEW.customer_person_id,OLD.revision,policy.revision,NEW.quote_currency,NEW.quote_minor,captain_amount,entry);
 END IF;
 SELECT * INTO p FROM finance.parcel_payments WHERE parcel_id=NEW.id;
 IF NEW.status='accepted' AND OLD.status<>'accepted' AND
  (p.parcel_id IS NULL OR NEW.quote_approved_revision IS NULL) THEN
  RAISE EXCEPTION 'Paid parcel required' USING ERRCODE='PT409'; END IF;
 IF p.parcel_id IS NOT NULL AND NEW.status='quoted' AND
  (NEW.quote_approved_revision IS NULL OR NEW.quote_minor IS DISTINCT FROM p.amount_minor OR NEW.quote_currency IS DISTINCT FROM p.currency) THEN
  RAISE EXCEPTION 'Paid quote cannot be replaced' USING ERRCODE='PT409'; END IF;
 IF NEW.status IN ('cancelled','returned','delivered') AND NEW.status<>OLD.status AND p.parcel_id IS NOT NULL THEN
  IF EXISTS(SELECT FROM finance.parcel_payment_results WHERE parcel_id=NEW.id) THEN
   RAISE EXCEPTION 'Parcel already resolved' USING ERRCODE='PT409'; END IF;
  escrow:=finance.ensure_account('platform',0,'escrow',p.currency);
  IF NEW.status='delivered' THEN
   IF NEW.captain_person_id IS NULL OR OLD.status<>'in_transit' THEN
    RAISE EXCEPTION 'Delivery evidence required' USING ERRCODE='PT409'; END IF;
   captain:=finance.ensure_account('captain',NEW.captain_person_id,'earned',p.currency);
   revenue:=finance.ensure_account('platform',0,'revenue',p.currency);
   entry:=finance.parcel_transfer(NEW.id,'settle',p.currency,p.amount_minor,escrow,captain,revenue,p.amount_minor-p.captain_minor);
   INSERT INTO finance.parcel_payment_results(parcel_id,outcome,captain_id,entry_id) VALUES(NEW.id,'settled',NEW.captain_person_id,entry);
  ELSE
   customer:=finance.ensure_account('customer',p.customer_id,'available',p.currency);
   entry:=finance.parcel_transfer(NEW.id,'refund',p.currency,p.amount_minor,escrow,customer,NULL,0);
   INSERT INTO finance.parcel_payment_results(parcel_id,outcome,entry_id) VALUES(NEW.id,'refunded',entry);
  END IF;
 END IF;
 IF NEW.status='delivered' AND OLD.status<>'delivered' AND p.parcel_id IS NULL THEN
  RAISE EXCEPTION 'Paid parcel required' USING ERRCODE='PT409'; END IF;
 RETURN NEW;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.handle_parcel_payment() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.parcel_payment_view(parcel bigint, captain_view boolean) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $$
 SELECT jsonb_build_object('paymentStatus',coalesce(
  (SELECT r.outcome FROM finance.parcel_payment_results r WHERE r.parcel_id=parcel),
  (SELECT 'held' FROM finance.parcel_payments p WHERE p.parcel_id=parcel),'unpaid'))
  || CASE WHEN captain_view THEN jsonb_build_object('captainEarningsMinor',
   (SELECT p.captain_minor FROM finance.parcel_payments p WHERE p.parcel_id=parcel))
   ELSE '{}'::jsonb END
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.parcel_payment_view(parcel bigint, captain_view boolean) FROM PUBLIC;
