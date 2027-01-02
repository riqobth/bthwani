-- Exercise the real checkout and merchant transition with synthetic agreements.
BEGIN;
DO $$
DECLARE shop bigint; item bigint; owner uuid; customer uuid; version uuid:=gen_random_uuid();
 ord bigint; rev bigint; merchant bigint; fee bigint; avail bigint; expense bigint; entry bigint; rem bigint; key uuid:=gen_random_uuid();
BEGIN
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='سوق الحي التجريبي';
 SELECT id INTO STRICT item FROM catalog.store_items WHERE store_id=shop ORDER BY id LIMIT 1;
 SELECT provider_subject INTO STRICT owner FROM identity.identity_links WHERE person_id=1;
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(version,shop,'YER',500,'order_total','store','cash','truncate_minor',tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
 IF finance.consent_merchant_agreement_version(owner,shop,version) IS NULL THEN RAISE EXCEPTION 'Consent failed'; END IF;
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(version,1,5,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,5,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 IF finance.customer_checkout_payment_readiness(shop,'YER')<>'pickup_cash' THEN RAISE EXCEPTION 'Readiness mismatch'; END IF;
 ord:=commerce.create_order_with_tender(customer,shop,gen_random_uuid(),ARRAY[item],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'cash',true);
 IF ord<=0 THEN RAISE EXCEPTION 'Pickup checkout rejected: %',ord; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=ord;
 rev:=commerce.transition_store_order(owner,shop,ord,rev,'accept');
 IF rev<=0 THEN RAISE EXCEPTION 'Accept failed'; END IF;
 rev:=commerce.transition_store_order(owner,shop,ord,rev,'mark_ready');
 IF rev<=0 THEN RAISE EXCEPTION 'Ready failed'; END IF;
 rev:=commerce.transition_store_order(owner,shop,ord,rev,'complete');
 IF rev<=0 OR NOT EXISTS(SELECT FROM finance.store_pickup_cash_receipts WHERE order_id=ord)
 THEN RAISE EXCEPTION 'Completion failed'; END IF;
 SELECT merchant_id,commission_minor INTO STRICT merchant,fee FROM finance.store_pickup_cash_receipts WHERE order_id=ord;
 IF fee>0 THEN
  avail:=finance.ensure_account('merchant',merchant,'available','YER');
  expense:=finance.ensure_account('platform',0,'expense','YER');
  entry:=finance.next_entry('synthetic_pickup_funding:'||ord,'topup',merchant,'YER',fee);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,expense,-fee),(entry,avail,fee);
  UPDATE finance.accounts SET balance_minor=balance_minor-fee WHERE id=expense;
  UPDATE finance.accounts SET balance_minor=balance_minor+fee WHERE id=avail;
  IF finance.remit_pickup_commission(gen_random_uuid(),merchant,'YER',fee,key)<>0
   THEN RAISE EXCEPTION 'Unauthorized remittance'; END IF;
  IF finance.remit_pickup_commission(owner,merchant,'YER',fee+1,key)<>-1
   THEN RAISE EXCEPTION 'Overpayment accepted'; END IF;
  IF finance.merchant_pickup_commission_balances(customer) IS NOT NULL
   OR finance.remit_owned_pickup_commission(customer,'YER',fee,key)<>0
   THEN RAISE EXCEPTION 'Unauthorized owner access'; END IF;
  IF NOT EXISTS(SELECT FROM jsonb_array_elements(finance.merchant_pickup_commission_balances(owner)) b
   WHERE b->>'currency'='YER' AND (b->>'outstandingMinor')::bigint>=fee
     AND (b->>'availableMinor')::bigint>=fee)
   THEN RAISE EXCEPTION 'Commission balance readback failed'; END IF;
  rem:=finance.remit_owned_pickup_commission(owner,'YER',fee,key);
  IF rem<=0 OR finance.remit_owned_pickup_commission(owner,'YER',fee,key)<>rem
   OR finance.remit_pickup_commission(owner,merchant,'YER',fee+1,key)<>-1
   THEN RAISE EXCEPTION 'Remittance replay failed'; END IF;
  IF (SELECT sum(amount_minor::numeric) FROM finance.postings WHERE entry_id=rem)<>0
   THEN RAISE EXCEPTION 'Unbalanced remittance'; END IF;
 END IF;
 IF NOT EXISTS(SELECT FROM commerce.customer_orders WHERE id=ord AND payment_status='cash_collected')
 THEN RAISE EXCEPTION 'Customer collection readback failed'; END IF;
END $$;
ROLLBACK;
