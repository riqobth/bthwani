-- Exercise each customer choice through the actual Store transitions and Finance.
BEGIN;
DO $$
DECLARE shop bigint; item bigint; owner uuid; customer uuid; version uuid:=gen_random_uuid();
 ord bigint; rev bigint; wallet bigint; expense bigint; funding bigint; held bigint; total bigint;
 mode text; cancellation bigint; replay bigint; preview jsonb; reviewer uuid; policy jsonb; receipt finance.store_pickup_cash_receipts%ROWTYPE; key uuid;
BEGIN
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='سوق الحي التجريبي';
 SELECT id INTO STRICT item FROM catalog.store_items WHERE store_id=shop ORDER BY id LIMIT 1;
 SELECT provider_subject INTO STRICT owner FROM identity.identity_links WHERE person_id=1;
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(version,shop,'YER',5000,'order_total','store','choice','truncate_minor',tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
 IF finance.consent_merchant_agreement_version(owner,shop,version) IS NULL THEN RAISE EXCEPTION 'Consent failed'; END IF;
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref) VALUES(version,1,5,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,5,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 IF finance.customer_checkout_payment_readiness(shop,'YER')<>'pickup_choice' THEN RAISE EXCEPTION 'Choice not offered'; END IF;
 wallet:=finance.ensure_account('customer',7101,'available','YER');
 expense:=finance.ensure_account('platform',0,'expense','YER');
 funding:=finance.next_entry('synthetic_choice_funding:'||version,'topup',7101,'YER',1000);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(funding,expense,-1000),(funding,wallet,1000);
 UPDATE finance.accounts SET balance_minor=balance_minor-1000 WHERE id=expense;
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=wallet;
 FOREACH mode IN ARRAY ARRAY['wallet','cash','mixed'] LOOP
  key:=gen_random_uuid();
  IF mode='mixed' THEN
   ord:=commerce.create_order_with_mixed_tender(customer,shop,key,ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,true,NULL,NULL,NULL,1);
  ELSE
   ord:=commerce.create_order_with_tender(customer,shop,key,ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,mode,mode='cash');
  END IF;
  IF ord<=0 THEN RAISE EXCEPTION 'Creation % failed %',mode,ord; END IF;
  SELECT total_minor,revision INTO total,rev FROM commerce.orders WHERE id=ord;
  IF mode IN ('wallet','mixed') THEN
   IF commerce.store_order_acceptance_ready(owner,shop,ord) THEN RAISE EXCEPTION 'Unfunded % accepted',mode; END IF;
   held:=finance.hold_order_payment_fenced(customer,ord,gen_random_uuid(),rev,total,'YER');
   IF held<=0 THEN RAISE EXCEPTION 'Hold % failed %',mode,held; END IF;
  END IF;
  IF NOT commerce.store_order_acceptance_ready(owner,shop,ord) THEN RAISE EXCEPTION 'Not ready %',mode; END IF;
  rev:=commerce.transition_store_order(owner,shop,ord,rev,'accept');
  IF rev<=0 THEN RAISE EXCEPTION 'Accept % failed',mode; END IF;
  rev:=commerce.transition_store_order(owner,shop,ord,rev,'mark_ready');
  IF rev<=0 THEN RAISE EXCEPTION 'Ready % failed',mode; END IF;
  rev:=commerce.transition_store_order(owner,shop,ord,rev,'complete');
  IF rev<=0 THEN RAISE EXCEPTION 'Complete % failed',mode; END IF;
  IF mode IN ('cash','mixed') THEN
   SELECT * INTO STRICT receipt FROM finance.store_pickup_cash_receipts WHERE order_id=ord;
   IF receipt.wallet_minor<>(CASE WHEN mode='mixed' THEN 1 ELSE 0 END) OR receipt.commission_minor<>trunc(total::numeric*5000/10000)
    OR (mode='mixed' AND receipt.wallet_entry_id IS NULL) OR (mode='cash' AND receipt.wallet_entry_id IS NOT NULL)
    OR EXISTS(SELECT FROM finance.cod_custody WHERE order_id=ord)
   THEN RAISE EXCEPTION 'Pickup settlement % invalid',mode; END IF;
   IF mode='mixed' AND ((SELECT sum(amount_minor::numeric) FROM finance.postings WHERE entry_id=receipt.wallet_entry_id)<>0
    OR finance.order_tender_for_party(customer,ord,NULL)->>'state'<>'settled')
   THEN RAISE EXCEPTION 'Mixed wallet settlement invalid'; END IF;
  ELSIF EXISTS(SELECT FROM finance.store_pickup_cash_receipts WHERE order_id=ord) THEN
   RAISE EXCEPTION 'Wallet incorrectly collected cash';
  END IF;
 END LOOP;
 SELECT provider_subject INTO STRICT reviewer FROM identity.identity_links WHERE person_id=5;
 policy:=commerce.publish_cancellation_policy(reviewer,gen_random_uuid(),
   coalesce((SELECT h.version FROM commerce.order_cancellation_policy_head h WHERE h.singleton),0),true,true,true,true);
 IF policy->>'version' IS NULL THEN RAISE EXCEPTION 'Cancellation policy setup failed'; END IF;
 FOREACH mode IN ARRAY ARRAY['cash','mixed'] LOOP
  key:=gen_random_uuid();
  IF mode='mixed' THEN
   ord:=commerce.create_order_with_mixed_tender(customer,shop,key,ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,true,NULL,NULL,NULL,1);
  ELSE
   ord:=commerce.create_order_with_tender(customer,shop,key,ARRAY[item],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,mode,true);
  END IF;
  IF ord<=0 THEN RAISE EXCEPTION 'Cancellation checkout % failed: %',mode,ord; END IF;
  SELECT total_minor,revision INTO total,rev FROM commerce.orders WHERE id=ord;
  IF mode='mixed' THEN
   held:=finance.hold_order_payment_fenced(customer,ord,gen_random_uuid(),rev,total,'YER');
   IF held<=0 THEN RAISE EXCEPTION 'Cancellation hold failed'; END IF;
  END IF;
  preview:=commerce.order_cancellation_preview(customer,ord,NULL);
  cancellation:=commerce.cancel_customer_order(customer,ord,rev);
  replay:=commerce.cancel_customer_order(customer,ord,rev);
  IF cancellation<>rev+1 OR replay<>rev+1
   OR EXISTS(SELECT FROM finance.store_pickup_cash_receipts WHERE order_id=ord)
   OR (mode='mixed' AND NOT finance.mixed_wallet_release_evidence(ord))
  THEN RAISE EXCEPTION 'Pickup % cancellation % replay % evidence % preview % failed',mode,cancellation,replay,
   finance.mixed_wallet_release_evidence(ord),preview; END IF;
 END LOOP;

END $$;
ROLLBACK;
