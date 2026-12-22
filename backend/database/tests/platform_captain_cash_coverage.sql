\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?cash_concurrency}
SET LOCAL bthwani.cash_concurrency='on';
\endif
-- Synthetic actors, terms and funding only. Nothing is committed.
INSERT INTO identity.people(id) VALUES (93001),(93002),(93003),(93004),(93005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('93001000-0000-4000-8000-000000000001',93001),
 ('93002000-0000-4000-8000-000000000001',93002),
 ('93003000-0000-4000-8000-000000000001',93003),
 ('93004000-0000-4000-8000-000000000001',93004),
 ('93005000-0000-4000-8000-000000000001',93005);
INSERT INTO operators.operators(id,person_id,state) VALUES (93001,93001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (93002,93002,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until)
VALUES (93004,true,now()+interval '1 hour'),(93005,true,now()+interval '1 hour');
DO $$
DECLARE
 op uuid:='93001000-0000-4000-8000-000000000001';
 merchant uuid:='93002000-0000-4000-8000-000000000001';
 customer uuid:='93003000-0000-4000-8000-000000000001';
 captain uuid:='93004000-0000-4000-8000-000000000001';
 other uuid:='93005000-0000-4000-8000-000000000001';
 version uuid:='93000000-0000-4000-8000-000000000001';
 city bigint; area bigint; store bigint; item bigint; first_order bigint; second_order bigint;
 acc bigint; clearing bigint; entry bigint; rev bigint; receipt jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة الاختبار النقدي');
 area:=geography.create_service_area(op,city,'منطقة الاختبار');
 store:=merchants.create_draft(merchant,'93002000-0000-4000-8000-000000000002','متجر الاختبار النقدي');
 ASSERT merchants.save_draft(merchant,store,1,'متجر الاختبار النقدي','عدن','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,'93002000-0000-4000-8000-000000000003','صنف','علبة',500,'YER',10,true);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(version,store,'YER',400,'order_total','platform','cash','truncate_minor',
        tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES(version,93002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(version,93002,93001,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,93001,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 ASSERT commerce.create_order_with_tender(customer,store,'93003000-0000-4000-8000-000000000010',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'wallet')=-1;
 ASSERT NOT EXISTS (SELECT FROM commerce.orders WHERE request_id='93003000-0000-4000-8000-000000000010');
 first_order:=commerce.create_order_with_tender(customer,store,'93003000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash');
 ASSERT first_order>0;
 ASSERT commerce.create_order_with_tender(customer,store,'93003000-0000-4000-8000-000000000011',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash')=first_order;
 ASSERT finance.hold_order_payment(customer,first_order,gen_random_uuid())=-1;
 second_order:=commerce.create_order_with_tender(customer,store,'93003000-0000-4000-8000-000000000012',
   ARRAY[item],ARRAY[1],'delivery',area,'شارع','مستلم','bthwani',NULL,NULL,NULL,'cash');
 ASSERT second_order>0;
 -- Synthetic confirmed funding, balanced against clearing.
 acc:=finance.ensure_account('captain',93004,'available','YER');
 clearing:=finance.ensure_account('platform',0,'clearing','YER');
 entry:=finance.next_entry('fixture_captain_topup','topup',93004,'YER',750);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-750),(entry,acc,750);
 UPDATE finance.accounts SET balance_minor=balance_minor-750 WHERE id=clearing;
 UPDATE finance.accounts SET balance_minor=balance_minor+750 WHERE id=acc;
 UPDATE commerce.orders SET status='ready' WHERE id IN (first_order,second_order);
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(customer,first_order,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(customer,second_order,rev,'request',NULL)>0;
 -- Leave both offers ready for competing transactions in the disposable verifier.
 IF current_setting('bthwani.cash_concurrency',true)='on' THEN RETURN; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(captain,first_order,rev,'claim',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(captain,second_order,rev,'claim',NULL)=-1;
 ASSERT finance.list_captain_cod_custody(captain)->'coverage' @>
   '[{"currency":"YER","availableMinor":250,"reservedMinor":500}]'::jsonb;
 ASSERT NOT EXISTS (SELECT FROM finance.cod_reservations WHERE order_id=second_order);
 SELECT revision INTO rev FROM commerce.orders WHERE id=first_order;
 ASSERT fulfillment.transition(captain,first_order,rev,'decline',NULL)>0;
 ASSERT EXISTS (SELECT FROM finance.cod_reservations WHERE order_id=first_order AND state='released');
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(captain,second_order,rev,'claim',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(merchant,second_order,rev,'authorize',store)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(captain,second_order,rev,'pickup',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=second_order;
 ASSERT fulfillment.transition(customer,second_order,rev,'receive',NULL)>0;
 ASSERT finance.record_cod_collection(other,second_order,'93004000-0000-4000-8000-000000000001')='404'::jsonb;
 receipt:=finance.record_cod_collection(captain,second_order,'93004000-0000-4000-8000-000000000001');
 ASSERT receipt->>'status'='collected';
 ASSERT receipt->>'collectionMode'='retain';
 ASSERT finance.settle_cod_handover(op,second_order,gen_random_uuid())='409'::jsonb;
 ASSERT finance.settle_cod_handover(customer,second_order,gen_random_uuid())='403'::jsonb;
 ASSERT finance.record_cod_collection(captain,second_order,'93004000-0000-4000-8000-000000000001')=receipt;
 ASSERT finance.record_cod_collection(captain,second_order,gen_random_uuid())='409'::jsonb;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=acc)=250;
 ASSERT finance.list_captain_cod_custody(captain)->'coverage' @>
   '[{"currency":"YER","availableMinor":250,"reservedMinor":0}]'::jsonb;
 ASSERT EXISTS (SELECT FROM finance.cod_reservations WHERE order_id=second_order AND state='collected');
 ASSERT NOT EXISTS (SELECT FROM finance.cod_custody WHERE order_id=second_order AND status='handed_over');
 ASSERT finance.settle_order_by_policy(customer,second_order)=-2;
 ASSERT finance.settle_order_by_policy(op,second_order)>0;
 IF to_regprocedure('commerce.customer_order_qualification(uuid)') IS NOT NULL THEN
   ASSERT commerce.customer_order_qualification(customer)='{"verifiedSuccessfulOrderCount":1,"requiresReview":false}'::jsonb;
   UPDATE finance.journal_entries SET currency='USD'
   WHERE id=(SELECT collect_entry_id FROM finance.cod_custody WHERE order_id=second_order);
   ASSERT commerce.customer_order_qualification(customer)='{"verifiedSuccessfulOrderCount":0,"requiresReview":true}'::jsonb;
   UPDATE finance.journal_entries SET currency='YER'
   WHERE id=(SELECT collect_entry_id FROM finance.cod_custody WHERE order_id=second_order);
 END IF;
 ASSERT finance.settle_order_by_policy(op,second_order)=
    (SELECT id FROM finance.journal_entries WHERE idempotency_key='order_settle:'||second_order::text);
 ASSERT (SELECT sum(p.amount_minor) FROM finance.postings p JOIN finance.journal_entries e ON e.id=p.entry_id
         WHERE e.reference_id=second_order AND e.reference_type IN ('cod_collect','order_settle'))=0;
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE provider_subject=customer AND id=second_order)='settled';
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT NOT has_table_privilege('finance.cod_reservations','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege('finance.reserve_platform_cod(bigint,bigint,bigint)','EXECUTE');
 ASSERT NOT has_function_privilege('finance.collect_platform_cod(bigint,bigint,uuid)','EXECUTE');
END;
$$;
\if :{?cash_concurrency}
COMMIT;
\else
ROLLBACK;
\endif
