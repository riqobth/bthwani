\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?payout_concurrency}
SET LOCAL bthwani.payout_concurrency='on';
\endif
INSERT INTO identity.people(id) VALUES (19993901),(19993902),(19993903),(19993904),(19993905);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19993901-0000-4000-8000-000000000001',19993901),
 ('19993902-0000-4000-8000-000000000001',19993902),
 ('19993903-0000-4000-8000-000000000001',19993903),
 ('19993904-0000-4000-8000-000000000001',19993904),
 ('19993905-0000-4000-8000-000000000001',19993905);
INSERT INTO operators.operators(id,person_id,state) VALUES (19993901,19993901,'active'),(19993902,19993902,'active');
INSERT INTO finance.synthetic_payout_reviewers(person_id) VALUES (19993901),(19993902);
INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (19993901);
INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES (19993901);
INSERT INTO merchants.merchants(id,person_id,state) VALUES(29993903,19993903,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
 (19993902,true,now()+interval '1 hour'),(19993905,true,now()+interval '1 hour');
INSERT INTO finance.synthetic_captain_wallet_bindings(provider,wallet_ref,person_id) VALUES
 ('synthetic-a','23900000-0000-4000-8000-000000000002',19993902),
 ('synthetic-a','23900000-0000-4000-8000-000000000005',19993905);
INSERT INTO finance.synthetic_captain_wallet_versions(person_id,provider,version,wallet_ref) VALUES
 (19993902,'synthetic-a',0,'23900000-0000-4000-8000-000000000002'),
 (19993905,'synthetic-a',0,'23900000-0000-4000-8000-000000000005');
INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id) VALUES
 ('synthetic-a','23900000-0000-4000-8000-000000000003',19993903,29993903);
INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref) VALUES
 (29993903,19993903,'synthetic-a',0,'23900000-0000-4000-8000-000000000003');
DO $$
DECLARE op uuid:='19993901-0000-4000-8000-000000000001'; captain uuid:='19993902-0000-4000-8000-000000000001';
 merchant uuid:='19993903-0000-4000-8000-000000000001'; customer uuid:='19993904-0000-4000-8000-000000000001';
 other uuid:='19993905-0000-4000-8000-000000000001';
 req uuid:='23910000-0000-4000-8000-000000000001'; rejected uuid:='23910000-0000-4000-8000-000000000002';
 canceled uuid:='23910000-0000-4000-8000-000000000003';
 merchant_req uuid:='23910000-0000-4000-8000-000000000004'; success_req uuid:='23910000-0000-4000-8000-000000000005';
 cap_req uuid:='23910000-0000-4000-8000-000000000006';
 suspended_req uuid:='23910000-0000-4000-8000-000000000007'; replacement uuid:='23900000-0000-4000-8000-000000000012';
 city bigint; area bigint; store bigint; item bigint; version uuid:='23920000-0000-4000-8000-000000000001';
 o1 bigint; o2 bigint; rev bigint; funded bigint; earned bigint; clearing bigint; expense bigint; entry bigint;
 r jsonb; a jsonb; b jsonb; x bigint;
BEGIN
 city:=geography.create_city(op,'YE','مدينة اختبار صرف الكابتن ٢٣٩'); ASSERT city>0;
 area:=geography.create_service_area(op,city,'منطقة صرف الكابتن ٢٣٩'); ASSERT area>0;
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر صرف الكابتن ٢٣٩');
 ASSERT merchants.save_draft(merchant,store,1,'متجر صرف الكابتن ٢٣٩','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'صنف','علبة',500,'YER',10,true);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(version,store,'YER',400,'order_total','platform','cash','truncate_minor',
   tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES(version,19993903,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(version,19993903,19993901,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,19993901,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 PERFORM finance.approve_captain_pay_policy(op,gen_random_uuid(),'YER',1000);
 funded:=finance.ensure_account('captain',19993902,'available','YER');
 earned:=finance.ensure_account('captain',19993902,'earned','YER');
 clearing:=finance.ensure_account('platform',0,'clearing','YER');
 expense:=finance.ensure_account('platform',0,'expense','YER');
 entry:=finance.next_entry('v239_fixture_funding','topup',19993902,'YER',200);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-200),(entry,funded,200);
 UPDATE finance.accounts SET balance_minor=balance_minor-200 WHERE id=clearing;
 UPDATE finance.accounts SET balance_minor=balance_minor+200 WHERE id=funded;
 entry:=finance.next_entry('v239_fixture_earning','captain_earn',1,'YER',1000);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,expense,-1000),(entry,earned,1000);
 UPDATE finance.accounts SET balance_minor=balance_minor-1000 WHERE id=expense;
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=earned;
 o1:=commerce.create_order_with_tender(customer,store,'23940000-0000-4000-8000-000000000001',ARRAY[item],ARRAY[1],
   'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true);
 o2:=commerce.create_order_with_tender(customer,store,'23940000-0000-4000-8000-000000000002',ARRAY[item],ARRAY[1],
   'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true);
 ASSERT o1>0 AND o2>0;
 UPDATE commerce.orders SET status='ready' WHERE id IN (o1,o2);
 SELECT revision INTO rev FROM commerce.orders WHERE id=o1;
 ASSERT fulfillment.transition(customer,o1,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=o1;
 ASSERT fulfillment.transition(captain,o1,rev,'claim',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=o2;
 ASSERT fulfillment.transition(customer,o2,rev,'request',NULL)>0;
 ASSERT EXISTS(SELECT FROM finance.cod_source_allocations WHERE order_id=o1 AND funded_minor=200 AND earned_minor=300);
 IF current_setting('bthwani.payout_concurrency',true)='on' THEN RETURN; END IF;
 ASSERT finance.captain_synthetic_payout_destinations(captain) @>
    '[{"provider":"synthetic-a","walletReference":"23900000-0000-4000-8000-000000000002","bindingVersion":0}]'::jsonb;
 BEGIN
  PERFORM finance.request_captain_synthetic_payout(captain,gen_random_uuid(),'synthetic-a','YER',701,0);
  RAISE EXCEPTION 'Reserved COD funds used for payout';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.request_captain_synthetic_payout(merchant,gen_random_uuid(),'synthetic-a','YER',1,0);
  RAISE EXCEPTION 'Merchant authorized as Captain';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 r:=finance.request_captain_synthetic_payout(captain,req,'synthetic-a','YER',700,0);
 ASSERT r->>'captainId'='19993902' AND r->>'status'='pending';
 ASSERT finance.request_captain_synthetic_payout(captain,req,'synthetic-a','YER',700,0)=r;
 ASSERT finance.captain_synthetic_payout(other,req) IS NULL;
 ASSERT finance.operator_synthetic_payout(op,req) IS NULL;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(finance.list_synthetic_payouts(op)) elem(value)
   WHERE elem.value->>'requestId'=req::text);
 ASSERT (SELECT count(*) FROM jsonb_array_elements(finance.list_captain_synthetic_payouts(op)) elem(value)
   WHERE elem.value->>'requestId'=req::text)=1;
 x:=finance.ensure_account('merchant',29993903,'available','YER');
 entry:=finance.next_entry('v239_fixture_merchant_funding','topup',29993903,'YER',500);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-500),(entry,x,500);
 UPDATE finance.accounts SET balance_minor=balance_minor-500 WHERE id=clearing;
 UPDATE finance.accounts SET balance_minor=balance_minor+500 WHERE id=x;
 a:=finance.request_merchant_synthetic_payout(merchant,merchant_req,'synthetic-a','YER',500,0);
 ASSERT a->>'merchantId'='29993903';
 ASSERT (SELECT count(*) FROM jsonb_array_elements(finance.list_synthetic_payouts(op)) elem(value)
   WHERE elem.value->>'requestId'=merchant_req::text)=1;
 ASSERT (SELECT count(*) FROM jsonb_array_elements(finance.list_captain_synthetic_payouts(op)) elem(value)
   WHERE elem.value->>'requestId'=req::text)=1;
 ASSERT finance.operator_captain_synthetic_payout(op,merchant_req) IS NULL;
 ASSERT finance.operator_synthetic_payout(op,req) IS NULL;
 ASSERT finance.review_captain_synthetic_payout(op,merchant_req,'approved','verified') IS NULL;
 ASSERT finance.review_synthetic_payout(op,merchant_req,'approved','verified')->>'status'='approved';
 ASSERT finance.apply_synthetic_payout_result(op,merchant_req,'synthetic-a',
   '23900000-0000-4000-8000-000000000003',merchant,'YER',500,'confirmed')->>'status'='confirmed';
 ASSERT finance.review_synthetic_payout(op,req,'approved','verified') IS NULL;
 BEGIN
  PERFORM finance.review_captain_synthetic_payout(captain,req,'approved','verified');
  RAISE EXCEPTION 'Self review accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 SELECT revision INTO rev FROM commerce.orders WHERE id=o2;
 ASSERT fulfillment.transition(captain,o2,rev,'claim',NULL)=-1;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=earned)=300;
 a:=finance.review_captain_synthetic_payout(op,req,'rejected','verified');
 ASSERT a->>'status'='rejected';
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=earned)=1000;
 ASSERT finance.cancel_captain_synthetic_payout(captain,canceled)='null'::jsonb;
 BEGIN
  PERFORM finance.request_captain_synthetic_payout(captain,canceled,'synthetic-a','YER',1,0);
  RAISE EXCEPTION 'Canceled request accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 a:=finance.request_captain_synthetic_payout(captain,rejected,'synthetic-a','YER',700,0);
 ASSERT a->>'status'='pending';
 a:=finance.review_captain_synthetic_payout(op,rejected,'approved','verified');
 ASSERT a->>'status'='approved';
 ASSERT finance.captain_synthetic_payout_dispatch(op,rejected)->>'walletReference'='23900000-0000-4000-8000-000000000002';
 b:=finance.apply_captain_synthetic_payout_result(op,rejected,'synthetic-a','23900000-0000-4000-8000-000000000002',
   captain,'YER',700,'pending');
 ASSERT b->>'status'='approved';
 PERFORM finance.request_captain_synthetic_wallet_change(captain,'23930000-0000-4000-8000-000000000001','synthetic-a',replacement);
 PERFORM finance.review_captain_synthetic_wallet_change(op,'23930000-0000-4000-8000-000000000001','approved','verified',
   '23930000-0000-4000-8000-000000000002',captain,'synthetic-a',replacement,clock_timestamp()+interval '10 minutes');
 ASSERT finance.captain_synthetic_payout_dispatch(op,rejected)->>'walletReference'='23900000-0000-4000-8000-000000000002';
 BEGIN
  PERFORM finance.apply_captain_synthetic_payout_result(op,rejected,'synthetic-a',replacement,captain,'YER',700,'confirmed');
  RAISE EXCEPTION 'Redirected result accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 b:=finance.apply_captain_synthetic_payout_result(op,rejected,'synthetic-a','23900000-0000-4000-8000-000000000002',
   captain,'YER',700,'failed');
 ASSERT b->>'status'='failed' AND (SELECT balance_minor FROM finance.accounts WHERE id=earned)=1000;
 ASSERT finance.apply_captain_synthetic_payout_result(op,rejected,'synthetic-a','23900000-0000-4000-8000-000000000002',
   captain,'YER',700,'failed')=b;
 a:=finance.request_captain_synthetic_payout(captain,success_req,'synthetic-a','YER',700,1);
 x:=(a->>'holdEntryId')::bigint;
 ASSERT x>0 AND (SELECT sum(amount_minor) FROM finance.postings WHERE entry_id=x)=0;
 ASSERT finance.review_captain_synthetic_payout(op,success_req,'approved','verified')->>'status'='approved';
 b:=finance.apply_captain_synthetic_payout_result(op,success_req,'synthetic-a',replacement,captain,'YER',700,'confirmed');
 ASSERT b->>'status'='confirmed';
 ASSERT finance.apply_captain_synthetic_payout_result(op,success_req,'synthetic-a',replacement,captain,'YER',700,'confirmed')=b;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=earned)=300;
 BEGIN
  PERFORM finance.apply_captain_synthetic_payout_result(op,success_req,'synthetic-a',replacement,captain,'YER',700,'failed');
  RAISE EXCEPTION 'Conflicting terminal result accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 ASSERT (SELECT sum(amount_minor) FROM finance.postings WHERE entry_id=(b->>'settlementEntryId')::bigint)=0;
 -- Payout escrow retains combined capacity until success or release.
 funded:=finance.ensure_account('captain',19993905,'available','EUR');
 earned:=finance.ensure_account('captain',19993905,'earned','EUR');
 UPDATE finance.accounts SET balance_minor=9007199254740891 WHERE id=funded;
 UPDATE finance.accounts SET balance_minor=100 WHERE id=earned;
 ASSERT finance.request_captain_synthetic_payout(other,cap_req,'synthetic-a','EUR',100,0)->>'status'='pending';
 BEGIN
  UPDATE finance.accounts SET balance_minor=9007199254740892 WHERE id=funded;
  RAISE EXCEPTION 'Escrow capacity lost';
 EXCEPTION WHEN numeric_value_out_of_range THEN NULL; END;
 ASSERT finance.review_captain_synthetic_payout(op,cap_req,'rejected','verified')->>'status'='rejected';
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=earned)=100;
 ASSERT finance.request_captain_synthetic_payout(other,suspended_req,'synthetic-a','EUR',100,0)->>'status'='pending';
 ASSERT finance.review_captain_synthetic_payout(op,suspended_req,'approved','verified')->>'status'='approved';
 UPDATE fulfillment.captains SET active=false WHERE person_id=19993905;
 BEGIN
  PERFORM finance.captain_synthetic_payout(other,suspended_req);
  RAISE EXCEPTION 'Suspended Captain read allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 ASSERT finance.apply_captain_synthetic_payout_result(op,suspended_req,'synthetic-a',
   '23900000-0000-4000-8000-000000000005',other,'EUR',100,'confirmed')->>'status'='confirmed';
 ASSERT finance.list_captain_synthetic_payouts(op) IS NOT NULL;
 ASSERT finance.captain_synthetic_payouts(captain) IS NOT NULL;
END;
$$;
\if :{?payout_concurrency}
COMMIT;
\else
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT NOT has_table_privilege('finance.synthetic_payout_reviews','INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege('finance.payout_post(uuid,text,bigint,text,bigint,text)','EXECUTE');
 ASSERT NOT has_function_privilege('finance.review_payout_for_role(uuid,uuid,text,text,text)','EXECUTE');
 ASSERT finance.captain_synthetic_payout('19993902-0000-4000-8000-000000000001',
   '23910000-0000-4000-8000-000000000005')->>'status'='confirmed';
 ASSERT finance.operator_captain_synthetic_payout('19993901-0000-4000-8000-000000000001',
   '23910000-0000-4000-8000-000000000005')->>'captainId'='19993902';
 ASSERT finance.operator_synthetic_payout('19993901-0000-4000-8000-000000000001',
   '23910000-0000-4000-8000-000000000005') IS NULL;
END;
$$;
ROLLBACK;
\endif
