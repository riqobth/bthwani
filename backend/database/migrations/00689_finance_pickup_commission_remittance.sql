-- +goose Up
ALTER TABLE finance.journal_entries DROP CONSTRAINT journal_entries_reference_type_check;
ALTER TABLE finance.journal_entries ADD CONSTRAINT journal_entries_reference_type_check CHECK
 (reference_type IN ('topup','order_hold','order_release','order_settle','cod_collect','cod_handover',
 'payout_hold','payout_release','payout_settle','captain_earn','order_refund','period_adjustment','captain_tip','order_item_release',
 'gift_credit_issue','gift_credit_redeem','gift_credit_refund','platform_offer_settle','platform_offer_refund',
 'shopping_payment','shopping_refund','shopping_settle','parcel_payment','parcel_refund','parcel_settle',
 'pickup_cash_commission','pickup_commission_remittance'));
CREATE TABLE finance.pickup_commission_remittances (
 request_id uuid PRIMARY KEY,
 merchant_id bigint NOT NULL REFERENCES merchants.merchants(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 amount_minor bigint NOT NULL CHECK(amount_minor BETWEEN 1 AND 9007199254740991),
 entry_id bigint NOT NULL UNIQUE REFERENCES finance.journal_entries(id)
);

-- +goose StatementBegin
CREATE FUNCTION finance.remit_pickup_commission(subject uuid, target_merchant bigint, curr text, amount bigint, request_key uuid) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; previous finance.pickup_commission_remittances%ROWTYPE;
 available bigint; clearing bigint; balance bigint; debt bigint; entry bigint; outstanding numeric;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR curr IS NULL OR curr !~ '^[A-Z]{3}$' OR amount IS NULL OR amount NOT BETWEEN 1 AND 9007199254740991
 THEN RETURN -2; END IF;
 SELECT m.person_id INTO actor FROM merchants.merchants m
 JOIN identity.identity_links l ON l.person_id=m.person_id
 WHERE m.id=target_merchant AND m.state='active' AND l.provider_subject=subject
 FOR UPDATE OF m FOR SHARE OF l;
 IF NOT FOUND THEN RETURN 0; END IF;
 SELECT * INTO previous FROM finance.pickup_commission_remittances WHERE request_id=request_key;
 IF FOUND THEN
  IF previous.merchant_id=target_merchant AND previous.actor_id=actor
   AND previous.currency=curr AND previous.amount_minor=amount THEN RETURN previous.entry_id; END IF;
  RETURN -1;
 END IF;
 available:=finance.ensure_account('merchant',target_merchant,'available',curr);
 clearing:=finance.ensure_account('merchant',target_merchant,'clearing',curr);
 PERFORM id FROM finance.accounts WHERE id IN (available,clearing) ORDER BY id FOR UPDATE;
 SELECT balance_minor INTO balance FROM finance.accounts WHERE id=available;
 SELECT balance_minor INTO debt FROM finance.accounts WHERE id=clearing;
 SELECT coalesce((SELECT sum(commission_minor::numeric) FROM finance.store_pickup_cash_receipts
   WHERE merchant_id=target_merchant AND currency=curr),0)
  -coalesce((SELECT sum(amount_minor::numeric) FROM finance.pickup_commission_remittances
   WHERE merchant_id=target_merchant AND currency=curr),0) INTO outstanding;
 IF balance<amount OR debt>=0 OR amount::numeric> -debt::numeric OR amount::numeric>outstanding
 THEN RETURN -1; END IF;
 entry:=finance.next_entry('pickup_commission_remit:'||request_key::text,'pickup_commission_remittance',target_merchant,curr,amount);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,available,-amount),(entry,clearing,amount);
 UPDATE finance.accounts SET balance_minor=balance_minor-amount WHERE id=available;
 UPDATE finance.accounts SET balance_minor=balance_minor+amount WHERE id=clearing;
 INSERT INTO finance.pickup_commission_remittances VALUES(request_key,target_merchant,actor,curr,amount,entry);
 RETURN entry;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.remit_pickup_commission(subject uuid, target_merchant bigint, curr text, amount bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.remit_pickup_commission(subject uuid, target_merchant bigint, curr text, amount bigint, request_key uuid) TO scope_runtime;
