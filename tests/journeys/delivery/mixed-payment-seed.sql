-- Synthetic local live-profile fixture. The runner verifies the isolated
-- Compose project and uses the identities created by --delivery-demo.
\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE merchant uuid; op uuid; store bigint; item bigint; city bigint; area bigint;
  version uuid; account bigint; clearing bigint; entry bigint;
BEGIN
  SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
  SELECT provider_subject INTO STRICT op FROM identity.identity_links WHERE person_id=5;
  IF NOT EXISTS (SELECT FROM identity.identity_links WHERE person_id=7101)
     OR NOT EXISTS (SELECT FROM fulfillment.captains WHERE person_id=7102)
     OR NOT EXISTS (SELECT FROM operators.operators WHERE person_id=5 AND state='active')
  THEN RAISE EXCEPTION 'Run the synthetic delivery demo first'; END IF;
  IF EXISTS (SELECT FROM merchants.stores WHERE name='متجر اختبار الدفع المختلط') THEN
    RETURN;
  END IF;
  city:=geography.create_city(op,'YE','مدينة الدفع المختلط');
  area:=geography.create_service_area(op,city,'منطقة الدفع المختلط');
  store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر اختبار الدفع المختلط');
  ASSERT merchants.save_draft(merchant,store,1,'متجر اختبار الدفع المختلط','مدينة الدفع المختلط',
    'شارع الاختبار','مخبز','submitted')=2;
  ASSERT merchants.review_submission(op,store,2,'publish','')=3;
  ASSERT merchants.set_store_availability(merchant,store,1,true,'',false,true,
    next_service_area_ids=>ARRAY[area])=2;
  item:=catalog.create_item(merchant,store,gen_random_uuid(),'خبز الدفع المختلط','رغيف',500,'YER',20,true);
  ASSERT item>0;
  version:=gen_random_uuid();
  INSERT INTO finance.store_agreement_versions
    (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
  VALUES(version,store,'YER',400,'order_total','platform','mixed','truncate_minor',
    tstzrange(now()-interval '1 hour',now()+interval '24 hours','[)'),'synthetic_preview');
  INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
    VALUES(version,1,gen_random_uuid());
  INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
    VALUES(version,1,5,gen_random_uuid());
  INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
    SELECT id,store_id,currency,effective,5,gen_random_uuid()
      FROM finance.store_agreement_versions WHERE id=version;
  ASSERT finance.credit_customer_wallet(op,7101,gen_random_uuid(),2000,'YER')>0;
  IF NOT EXISTS (SELECT FROM finance.synthetic_captain_pay_policies WHERE currency='YER') THEN
    INSERT INTO finance.synthetic_captain_pay_policies(request_id,currency,amount_minor,funding,approved_by)
      VALUES(gen_random_uuid(),'YER',50,'platform',5);
  END IF;
  UPDATE fulfillment.captains SET available_until=now()+interval '2 hours' WHERE person_id=7102;
  account:=finance.ensure_account('captain',7102,'available','YER');
  clearing:=finance.ensure_account('platform',0,'clearing','YER');
  entry:=finance.next_entry('mixed_browser_captain','topup',7102,'YER',1000);
  INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-1000),(entry,account,1000);
  UPDATE finance.accounts SET balance_minor=balance_minor-1000 WHERE id=clearing;
  UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=account;
END $$;
COMMIT;
