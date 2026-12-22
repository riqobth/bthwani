\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?earnings_concurrency}
SET LOCAL bthwani.earnings_concurrency='on';
\endif
-- Synthetic actors, terms and funding only. Nothing is committed.
INSERT INTO identity.people(id) VALUES (93801),(93802),(93803),(93804),(93805);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('93801000-0000-4000-8000-000000000001',93801),
 ('93802000-0000-4000-8000-000000000001',93802),
 ('93803000-0000-4000-8000-000000000001',93803),
 ('93804000-0000-4000-8000-000000000001',93804),
 ('93805000-0000-4000-8000-000000000001',93805);
INSERT INTO operators.operators(id,person_id,state) VALUES (93801,93801,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (93802,93802,'active');
INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES (93801);
INSERT INTO fulfillment.captains(person_id,active,available_until)
VALUES (93804,true,now()+interval '1 hour'),(93805,true,now()+interval '1 hour');
DO $$
DECLARE
 op uuid:='93801000-0000-4000-8000-000000000001';
 merchant uuid:='93802000-0000-4000-8000-000000000001';
 customer uuid:='93803000-0000-4000-8000-000000000001';
 captain uuid:='93804000-0000-4000-8000-000000000001';
 other uuid:='93805000-0000-4000-8000-000000000001';
 version uuid:='93800000-0000-4000-8000-000000000001';
 city bigint; area bigint; store bigint; item bigint; first_order bigint; second_order bigint;
 acc bigint; clearing bigint; entry bigint; rev bigint; receipt jsonb; policy jsonb; wallet_store bigint; wallet_item bigint; wallet_order bigint; wallet_version uuid; customer_acc bigint; mixed_order bigint; race_one bigint; race_two bigint; legacy_one bigint; legacy_two bigint; legacy_rev_one bigint; legacy_rev_two bigint; resolution jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة اختبار أرباح الكابتن ٢٣٨');
 ASSERT city>0, 'Captain earnings city creation failed';
 area:=geography.create_service_area(op,city,'منطقة أرباح الكابتن ٢٣٨');
 ASSERT area>0, 'Captain earnings service area creation failed';
 store:=merchants.create_draft(merchant,'93802000-0000-4000-8000-000000000002','متجر اختبار أرباح الكابتن ٢٣٨');
 ASSERT merchants.save_draft(merchant,store,1,'متجر اختبار أرباح الكابتن ٢٣٨','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2, 'Captain earnings store availability failed';
 item:=catalog.create_item(merchant,store,'93802000-0000-4000-8000-000000000003','صنف','علبة',500,'YER',20,true);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(version,store,'YER',400,'order_total','platform','cash','truncate_minor',
        tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES(version,93802,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(version,93802,93801,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,93801,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 ASSERT commerce.create_order_with_tender(customer,store,'93803000-0000-4000-8000-000000000010',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'wallet')=-1;
 ASSERT NOT EXISTS (SELECT FROM commerce.orders WHERE request_id='93803000-0000-4000-8000-000000000010');
 first_order:=commerce.create_order_with_tender(customer,store,'93803000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true);
 ASSERT first_order>0;
 ASSERT commerce.create_order_with_tender(customer,store,'93803000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true)=first_order;
 ASSERT finance.hold_order_payment(customer,first_order,gen_random_uuid())=-1;
 second_order:=commerce.create_order_with_tender(customer,store,'93803000-0000-4000-8000-000000000012',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true);
 ASSERT second_order>0;
 -- One funded COD assignment, then a second covered by the first earning.
 acc:=finance.ensure_account('captain',93804,'available','YER');
 clearing:=finance.ensure_account('platform',0,'clearing','YER');
 entry:=finance.next_entry('v214_earnings_fixture_captain_topup','topup',93804,'YER',500);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-500),(entry,acc,500);
 UPDATE finance.accounts SET balance_minor=balance_minor-500 WHERE id=clearing;
 UPDATE finance.accounts SET balance_minor=balance_minor+500 WHERE id=acc;
 UPDATE commerce.orders SET status='ready' WHERE id IN (first_order,second_order);
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(customer,first_order,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(captain,first_order,rev,'claim',NULL)=-2;
 ASSERT NOT EXISTS(SELECT FROM finance.cod_reservations WHERE order_id=first_order);
 policy:=finance.approve_captain_pay_policy(op,'93800000-0000-4000-8000-000000000101','YER',700);
 ASSERT policy->>'amountMinor'='700' AND policy->>'funding'='platform';
 ASSERT finance.approve_captain_pay_policy(op,'93800000-0000-4000-8000-000000000101','YER',700)=policy;
 BEGIN
   PERFORM finance.approve_captain_pay_policy(op,'93800000-0000-4000-8000-000000000101','YER',701);
   RAISE EXCEPTION 'conflicting policy accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
   PERFORM finance.approve_captain_pay_policy(captain,gen_random_uuid(),'YER',700);
   RAISE EXCEPTION 'Captain approved policy';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 ASSERT finance.list_captain_earnings(op) IS NULL;
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(captain,first_order,rev,'claim',NULL)>0;
 ASSERT jsonb_array_length(finance.list_captain_earnings(captain)->'pending')=1;
 ASSERT finance.list_captain_earnings(captain)->'receipts'='[]'::jsonb;
 -- A later version cannot alter the claimed job.
 PERFORM finance.approve_captain_pay_policy(op,'93800000-0000-4000-8000-000000000102','YER',800);
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(merchant,first_order,rev,'authorize',store)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(captain,first_order,rev,'pickup',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(customer,first_order,rev,'receive',NULL)>0;
 ASSERT finance.list_captain_earnings(captain)->'receipts'='[]'::jsonb;
 receipt:=finance.record_cod_collection(captain,first_order,'93804000-0000-4000-8000-000000000001');
 ASSERT receipt->>'status'='collected';
 ASSERT finance.record_cod_collection(captain,first_order,'93804000-0000-4000-8000-000000000001')=receipt;
 ASSERT finance.list_captain_earnings(captain)->'balances' @>
    '[{"currency":"YER","confirmedMinor":700,"codReservedMinor":0,"availableMinor":700}]'::jsonb;
 ASSERT (finance.list_captain_earnings(captain)->'receipts'->0->>'amountMinor')::bigint=700;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(customer,second_order,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(captain,second_order,rev,'claim',NULL)>0;
 ASSERT EXISTS(SELECT FROM finance.cod_source_allocations WHERE order_id=second_order AND funded_minor=0 AND earned_minor=500);
 ASSERT finance.list_captain_earnings(captain)->'balances' @>
    '[{"currency":"YER","confirmedMinor":700,"codReservedMinor":500,"availableMinor":200}]'::jsonb;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(captain,second_order,rev,'decline',NULL)>0;
 ASSERT finance.list_captain_earnings(captain)->'balances' @>
    '[{"currency":"YER","confirmedMinor":700,"codReservedMinor":0,"availableMinor":700}]'::jsonb;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(customer,second_order,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(captain,second_order,rev,'claim',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(merchant,second_order,rev,'authorize',store)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(captain,second_order,rev,'pickup',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(customer,second_order,rev,'receive',NULL)>0;
 receipt:=finance.record_cod_collection(captain,second_order,gen_random_uuid());
 ASSERT receipt->>'status'='collected';
 ASSERT finance.list_captain_earnings(captain)->'balances' @>
    '[{"currency":"YER","confirmedMinor":1000,"codReservedMinor":0,"availableMinor":1000}]'::jsonb;
 ASSERT (SELECT count(*) FROM jsonb_array_elements(finance.list_operator_captain_earnings(op)) elem(value)
   WHERE elem.value->>'captainId'='93804')=2;
 ASSERT (SELECT sum(p.amount_minor) FROM finance.postings p JOIN finance.journal_entries e ON e.id=p.entry_id
    WHERE e.reference_type='captain_earn' AND e.reference_id IN (first_order,second_order))=0;
 ASSERT (SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id IN (first_order,second_order))=2;

 -- A mixed hold spends exactly its captured funded and earned portions.
 entry:=finance.next_entry('v214_earnings_fixture_captain_topup_2','topup',93804,'YER',250);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-250),(entry,acc,250);
 UPDATE finance.accounts SET balance_minor=balance_minor-250 WHERE id=clearing;
 UPDATE finance.accounts SET balance_minor=balance_minor+250 WHERE id=acc;
 mixed_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
   'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true);
 ASSERT mixed_order>0;
 UPDATE commerce.orders SET status='ready' WHERE id=mixed_order;
 SELECT revision INTO rev FROM commerce.orders WHERE id=mixed_order;
 ASSERT fulfillment.transition(customer,mixed_order,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=mixed_order;
 ASSERT fulfillment.transition(captain,mixed_order,rev,'claim',NULL)>0;
 ASSERT EXISTS(SELECT FROM finance.cod_source_allocations WHERE order_id=mixed_order AND funded_minor=250 AND earned_minor=250);
 ASSERT finance.list_captain_cod_custody(captain)->'coverage' @>
    '[{"currency":"YER","availableMinor":750,"reservedMinor":500}]'::jsonb;
 SELECT revision INTO rev FROM commerce.orders WHERE id=mixed_order;
 ASSERT fulfillment.transition(merchant,mixed_order,rev,'authorize',store)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=mixed_order;
 ASSERT fulfillment.transition(captain,mixed_order,rev,'pickup',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=mixed_order;
 ASSERT fulfillment.transition(customer,mixed_order,rev,'receive',NULL)>0;
 receipt:=finance.record_cod_collection(captain,mixed_order,gen_random_uuid());
 ASSERT receipt->>'status'='collected';
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=acc)=0;
 ASSERT finance.list_captain_earnings(captain)->'balances' @>
    '[{"currency":"YER","confirmedMinor":1550,"codReservedMinor":0,"availableMinor":1550}]'::jsonb;
 -- A wallet-paid platform delivery credits only after delivery and payment evidence.
 wallet_store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر محفظة أرباح الكابتن ٢٣٨');
 ASSERT merchants.save_draft(merchant,wallet_store,1,'متجر محفظة أرباح الكابتن ٢٣٨','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,wallet_store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,wallet_store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 wallet_item:=catalog.create_item(merchant,wallet_store,gen_random_uuid(),'صنف','علبة',500,'YER',20,true);
 wallet_version:=gen_random_uuid();
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(wallet_version,wallet_store,'YER',400,'order_total','platform','wallet','truncate_minor',
        tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES(wallet_version,93802,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(wallet_version,93802,93801,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,93801,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=wallet_version;
 customer_acc:=finance.ensure_account('customer',93803,'available','YER');
 entry:=finance.next_entry('v214_earnings_fixture_customer_topup','topup',93803,'YER',500);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-500),(entry,customer_acc,500);
 UPDATE finance.accounts SET balance_minor=balance_minor-500 WHERE id=clearing;
 UPDATE finance.accounts SET balance_minor=balance_minor+500 WHERE id=customer_acc;
 wallet_order:=commerce.create_order_with_tender(customer,wallet_store,gen_random_uuid(),ARRAY[wallet_item],ARRAY[1],
   'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'wallet');
 ASSERT wallet_order>0;
 ASSERT finance.hold_order_payment(customer,wallet_order,gen_random_uuid())>0;
 UPDATE commerce.orders SET status='ready' WHERE id=wallet_order;
 SELECT revision INTO rev FROM commerce.orders WHERE id=wallet_order;
 ASSERT fulfillment.transition(customer,wallet_order,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=wallet_order;
 ASSERT fulfillment.transition(captain,wallet_order,rev,'claim',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=wallet_order;
 ASSERT fulfillment.transition(merchant,wallet_order,rev,'authorize',wallet_store)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=wallet_order;
 ASSERT fulfillment.transition(captain,wallet_order,rev,'pickup',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=wallet_order;
 ASSERT fulfillment.transition(customer,wallet_order,rev,'receive',NULL)>0;
 ASSERT EXISTS(SELECT FROM finance.synthetic_captain_earnings WHERE order_id=wallet_order);
 ASSERT finance.list_captain_earnings(captain)->'balances' @>
   '[{"currency":"YER","confirmedMinor":2350,"codReservedMinor":0,"availableMinor":2350}]'::jsonb;
 PERFORM finance.confirm_captain_earnings(wallet_order);
 ASSERT (SELECT count(*) FROM finance.synthetic_captain_earnings WHERE order_id=wallet_order)=1;

 -- Simulate two pre-cutover claims with no captured pay evidence. One is
 -- resolved while in flight and the other after verified wallet delivery.
 entry:=finance.next_entry('v214_earnings_fixture_legacy_customer_topup','topup',93803,'YER',1000);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-1000),(entry,customer_acc,1000);
 UPDATE finance.accounts SET balance_minor=balance_minor-1000 WHERE id=clearing;
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=customer_acc;
 legacy_one:=commerce.create_order_with_tender(customer,wallet_store,gen_random_uuid(),ARRAY[wallet_item],ARRAY[1],
   'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'wallet');
 legacy_two:=commerce.create_order_with_tender(customer,wallet_store,gen_random_uuid(),ARRAY[wallet_item],ARRAY[1],
   'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'wallet');
 ASSERT legacy_one>0 AND legacy_two>0;
 ASSERT finance.hold_order_payment(customer,legacy_one,gen_random_uuid())>0;
 ASSERT finance.hold_order_payment(customer,legacy_two,gen_random_uuid())>0;
 UPDATE commerce.orders SET status='ready' WHERE id IN (legacy_one,legacy_two);
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_one;
 ASSERT fulfillment.transition(customer,legacy_one,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_two;
 ASSERT fulfillment.transition(customer,legacy_two,rev,'request',NULL)>0;
 ALTER TABLE fulfillment.events DISABLE TRIGGER capture_captain_pay_event;
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_one;
 ASSERT fulfillment.transition(captain,legacy_one,rev,'claim',NULL)>0;
 SELECT revision INTO legacy_rev_one FROM commerce.orders WHERE id=legacy_one;
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_two;
 ASSERT fulfillment.transition(captain,legacy_two,rev,'claim',NULL)>0;
 SELECT revision INTO legacy_rev_two FROM commerce.orders WHERE id=legacy_two;
 UPDATE fulfillment.events SET recorded_at=(SELECT installed_at-interval '1 second' FROM finance.captain_pay_cutover)
   WHERE (order_id,revision) IN ((legacy_one,legacy_rev_one),(legacy_two,legacy_rev_two));
 ALTER TABLE fulfillment.events ENABLE TRIGGER capture_captain_pay_event;
 ASSERT finance.list_operator_legacy_captain_pay(op) @>
   jsonb_build_array(jsonb_build_object('orderId',legacy_one),jsonb_build_object('orderId',legacy_two)),
   'Captain earnings legacy list omits fixture assignments';
 ASSERT finance.operator_legacy_captain_pay(op,legacy_one)->>'assignmentRevision'=legacy_rev_one::text;
 ASSERT finance.operator_legacy_captain_pay(op,legacy_two)->>'stage'='assigned';
 ASSERT finance.operator_legacy_captain_pay(op,first_order) IS NULL;
 ASSERT finance.operator_legacy_captain_pay(op,NULL) IS NULL;
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_two;
 ASSERT fulfillment.transition(merchant,legacy_two,rev,'authorize',wallet_store)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_two;
 ASSERT fulfillment.transition(captain,legacy_two,rev,'pickup',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_two;
 ASSERT fulfillment.transition(customer,legacy_two,rev,'receive',NULL)>0;
 ASSERT NOT EXISTS(SELECT FROM finance.synthetic_captain_earnings WHERE order_id=legacy_two);
 INSERT INTO operators.operators(id,person_id,state) VALUES(93804,93804,'active');
 INSERT INTO finance.synthetic_captain_pay_approvers(person_id) VALUES(93804);
 ASSERT finance.operator_legacy_captain_pay(captain,legacy_one) IS NULL;
 BEGIN
   PERFORM finance.resolve_legacy_captain_pay(captain,gen_random_uuid(),legacy_one,legacy_rev_one,
     (policy->>'version')::bigint,'verified');
   RAISE EXCEPTION 'Captain resolved own pay';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 resolution:=finance.resolve_legacy_captain_pay(op,'93800000-0000-4000-8000-000000000201',
   legacy_one,legacy_rev_one,(policy->>'version')::bigint,'verified');
 ASSERT finance.resolve_legacy_captain_pay(op,'93800000-0000-4000-8000-000000000201',
   legacy_one,legacy_rev_one,(policy->>'version')::bigint,'verified')=resolution;
 BEGIN
   PERFORM finance.resolve_legacy_captain_pay(op,'93800000-0000-4000-8000-000000000201',
     legacy_one,legacy_rev_one,(policy->>'version')::bigint,'different');
   RAISE EXCEPTION 'Conflicting legacy intent accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
   PERFORM finance.resolve_legacy_captain_pay(op,gen_random_uuid(),legacy_one,legacy_rev_one,
     (policy->>'version')::bigint,'verified');
   RAISE EXCEPTION 'Resolved assignment accepted again';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 ASSERT NOT EXISTS(SELECT FROM finance.synthetic_captain_earnings WHERE order_id=legacy_one);
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_one;
 ASSERT fulfillment.transition(merchant,legacy_one,rev,'authorize',wallet_store)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_one;
 ASSERT fulfillment.transition(captain,legacy_one,rev,'pickup',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=legacy_one;
 ASSERT fulfillment.transition(customer,legacy_one,rev,'receive',NULL)>0;
 ASSERT EXISTS(SELECT FROM finance.synthetic_captain_earnings WHERE order_id=legacy_one);
 PERFORM finance.resolve_legacy_captain_pay(op,gen_random_uuid(),legacy_two,legacy_rev_two,
   (policy->>'version')::bigint,'verified completed delivery');
 ASSERT EXISTS(SELECT FROM finance.synthetic_captain_earnings WHERE order_id=legacy_two);
 ASSERT finance.operator_legacy_captain_pay(op,legacy_one) IS NULL;
 ASSERT finance.operator_legacy_captain_pay(op,legacy_two) IS NULL;
 ASSERT finance.operator_legacy_captain_pay(op,legacy_two) IS NULL;
 ASSERT finance.captain_earning(captain,legacy_one)->>'orderId'=legacy_one::text;
 ASSERT finance.captain_earning(other,legacy_one) IS NULL;
 ASSERT finance.captain_earning(op,legacy_one) IS NULL;
 ASSERT finance.operator_captain_earning(op,legacy_two)->>'captainId'='93804';
 ASSERT finance.operator_captain_earning(op,999999999) IS NULL;
 BEGIN
   PERFORM finance.operator_captain_earning(other,legacy_two);
   RAISE EXCEPTION 'Unauthorized operator earning read';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 -- Commit two competing offers only for the disposable concurrency verifier.
 IF current_setting('bthwani.earnings_concurrency',true)='on' THEN
   race_one:=commerce.create_order_with_tender(customer,store,'93803000-0000-4000-8000-000000000021',
     ARRAY[item],ARRAY[4],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true);
   race_two:=commerce.create_order_with_tender(customer,store,'93803000-0000-4000-8000-000000000022',
     ARRAY[item],ARRAY[4],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash',true);
   ASSERT race_one>0 AND race_two>0;
   UPDATE commerce.orders SET status='ready' WHERE id IN (race_one,race_two);
   SELECT revision INTO rev FROM commerce.orders WHERE id=race_one;
   ASSERT fulfillment.transition(customer,race_one,rev,'request',NULL)>0;
   SELECT revision INTO rev FROM commerce.orders WHERE id=race_two;
   ASSERT fulfillment.transition(customer,race_two,rev,'request',NULL)>0;
 END IF;
END;
$$;
-- Combined funded and earned balances must remain within the public integer range.
DO $$
DECLARE funded bigint; earned bigint;
BEGIN
 funded:=finance.ensure_account('captain',93805,'available','USD');
 earned:=finance.ensure_account('captain',93805,'earned','USD');
 UPDATE finance.accounts SET balance_minor=9007199254740891 WHERE id=funded;
 UPDATE finance.accounts SET balance_minor=100 WHERE id=earned;
 BEGIN
   UPDATE finance.accounts SET balance_minor=101 WHERE id=earned;
   RAISE EXCEPTION 'combined coverage overflow accepted';
 EXCEPTION WHEN numeric_value_out_of_range THEN NULL; END;
 ASSERT (SELECT balance_minor FROM finance.captain_coverage_totals WHERE captain_id=93805 AND currency='USD')=9007199254740991;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT NOT has_table_privilege('finance.synthetic_captain_earnings','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege('finance.confirm_captain_earnings(bigint)','EXECUTE');
 ASSERT NOT has_function_privilege('finance.reserve_platform_cod(bigint,bigint,bigint)','EXECUTE');
 ASSERT jsonb_array_length(finance.list_captain_earnings('93804000-0000-4000-8000-000000000001')->'receipts')=6;
 ASSERT (SELECT count(*) FROM jsonb_array_elements(finance.list_operator_captain_earnings(
   '93801000-0000-4000-8000-000000000001')) elem(value) WHERE elem.value->>'captainId'='93804')=6;
 ASSERT (SELECT count(*) FROM jsonb_array_elements(finance.list_operator_captain_pay_policies(
   '93801000-0000-4000-8000-000000000001')) elem(value)
   WHERE elem.value->>'requestId' IN ('93800000-0000-4000-8000-000000000101','93800000-0000-4000-8000-000000000102'))=2;
 ASSERT finance.list_captain_earnings('93801000-0000-4000-8000-000000000001') IS NULL;
END;
$$;
\if :{?earnings_concurrency}
COMMIT;
\else
ROLLBACK;
\endif
