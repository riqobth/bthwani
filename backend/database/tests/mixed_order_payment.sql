\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96001),(96002),(96003),(96004),(96005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96001000-0000-4000-8000-000000000001',96001),
 ('96002000-0000-4000-8000-000000000001',96002),
 ('96003000-0000-4000-8000-000000000001',96003),
 ('96004000-0000-4000-8000-000000000001',96004),
 ('96005000-0000-4000-8000-000000000001',96005);
INSERT INTO operators.operators(id,person_id,state) VALUES (96001,96001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (96002,96002,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until)
VALUES (96004,true,now()+interval '1 hour'),(96005,true,now()+interval '1 hour');
DO $$
DECLARE
 op uuid:='96001000-0000-4000-8000-000000000001';
 merchant uuid:='96002000-0000-4000-8000-000000000001';
 customer uuid:='96003000-0000-4000-8000-000000000001';
 captain uuid:='96004000-0000-4000-8000-000000000001';
 other uuid:='96005000-0000-4000-8000-000000000001';
 version uuid:='96000000-0000-4000-8000-000000000001';
 request uuid:='96003000-0000-4000-8000-000000000010';
 cancel_request uuid:='96003000-0000-4000-8000-000000000013';
 hold_request uuid:='96003000-0000-4000-8000-000000000011';
 collect_request uuid:='96004000-0000-4000-8000-000000000012';
 city bigint; area bigint; store bigint; item bigint; oid bigint; cancelled bigint;
 acc bigint; clearing bigint; entry bigint; rev bigint; hold bigint; receipt jsonb; settlement bigint;
BEGIN
 INSERT INTO finance.synthetic_captain_pay_policies(request_id,currency,amount_minor,funding,approved_by)
 VALUES(gen_random_uuid(),'YER',50,'platform',96001);
 city:=geography.create_city(op,'YE','Mixed test city');
 area:=geography.create_service_area(op,city,'Mixed test area');
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Mixed test store');
 ASSERT merchants.save_categorized_draft(merchant,store,1,'Mixed test store','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'Mixed item','piece',500,'YER',10,true);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(version,store,'YER',400,'order_total','platform','mixed','truncate_minor',
        tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref) VALUES(version,96002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(version,96002,96001,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,96001,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
 ASSERT finance.customer_checkout_payment_readiness(store,'YER')='mixed';
 ASSERT commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
   'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,'wallet')=-1;
 ASSERT commerce.create_order_with_mixed_tender(customer,store,request,ARRAY[item],ARRAY[1],
   'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,false,NULL,NULL,NULL,300)=-5;
 ASSERT commerce.create_order_with_mixed_tender(customer,store,request,ARRAY[item],ARRAY[1],
   'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,true,NULL,NULL,NULL,500)=-1;
 ASSERT NOT EXISTS (SELECT FROM commerce.orders WHERE request_id=request);
 oid:=commerce.create_order_with_mixed_tender(customer,store,request,ARRAY[item],ARRAY[1],
   'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,true,NULL,NULL,NULL,300);
 ASSERT oid>0;
 ASSERT commerce.create_order_with_mixed_tender(customer,store,request,ARRAY[item],ARRAY[1],
   'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,true,NULL,NULL,NULL,300)=oid;
 ASSERT commerce.create_order_with_mixed_tender(customer,store,request,ARRAY[item],ARRAY[1],
   'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,true,NULL,NULL,NULL,301)=-1;
 ASSERT commerce.create_order_with_mixed_tender(customer,store,request,ARRAY[item],ARRAY[1],
   'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,false,NULL,NULL,NULL,300)=-1;
 ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid())=-1;
 ASSERT NOT finance.platform_cash_selected(oid);
 ASSERT finance.hold_order_payment_fenced(other,oid,gen_random_uuid(),1,500,'YER')=0;
 ASSERT finance.hold_order_payment_fenced(customer,oid,hold_request,1,500,'YER')=-3;
 ASSERT finance.credit_customer_wallet(op,96003,gen_random_uuid(),1000,'YER')>0;
 ASSERT finance.hold_order_payment_fenced(customer,oid,hold_request,1,499,'YER')=-1;
 hold:=finance.hold_order_payment_fenced(customer,oid,hold_request,1,500,'YER');
 ASSERT hold>0 AND finance.hold_order_payment_fenced(customer,oid,hold_request,1,500,'YER')=hold;
 ASSERT finance.hold_order_payment_fenced(customer,oid,gen_random_uuid(),1,500,'YER')=-1;
 ASSERT (SELECT amount_minor FROM finance.journal_entries WHERE id=hold)=300;
 ASSERT finance.read_order_payment_attempt(customer,oid,hold_request)->>'state'='held';
 ASSERT finance.order_tender_for_party(customer,oid,NULL)->>'state'='wallet_held';
 ASSERT finance.order_tender_for_party(merchant,oid,store)->>'state'='wallet_held';
 ASSERT finance.order_tender_for_party(op,oid,NULL)->>'state'='wallet_held';
 ASSERT finance.order_tender_for_party(other,oid,NULL) IS NULL;
 ASSERT finance.order_tender_for_party(customer,oid,store) IS NULL;
 UPDATE finance.journal_entries SET currency='USD' WHERE id=hold;
 ASSERT NOT finance.platform_cash_selected(oid);
 ASSERT finance.read_order_payment_attempt(customer,oid,hold_request)='503'::jsonb;
 UPDATE finance.journal_entries SET currency='YER' WHERE id=hold;
 ASSERT finance.platform_cash_selected(oid);
 cancelled:=commerce.create_order_with_mixed_tender(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
   'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,true,NULL,NULL,NULL,250);
 ASSERT cancelled>0;
 ASSERT finance.hold_order_payment_fenced(customer,cancelled,cancel_request,1,500,'YER')>0;
 ASSERT commerce.cancel_customer_order(customer,cancelled,1)=2;
 ASSERT (SELECT amount_minor FROM finance.journal_entries WHERE idempotency_key='order_release:'||cancelled)=250;
 ASSERT NOT finance.platform_cash_selected(cancelled);
 ASSERT finance.read_order_payment_attempt(customer,cancelled,cancel_request)->>'state'='released';
 ASSERT finance.order_tender_for_party(customer,cancelled,NULL)->>'state'='released';
 UPDATE finance.journal_entries SET currency='USD' WHERE idempotency_key='order_release:'||cancelled;
 ASSERT finance.read_order_payment_attempt(customer,cancelled,cancel_request)='503'::jsonb;
 UPDATE finance.journal_entries SET currency='YER' WHERE idempotency_key='order_release:'||cancelled;
 acc:=finance.ensure_account('captain',96004,'available','YER');
 clearing:=finance.ensure_account('platform',0,'clearing','YER');
 entry:=finance.next_entry('mixed_fixture_captain','topup',96004,'YER',200);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,clearing,-200),(entry,acc,200);
 UPDATE finance.accounts SET balance_minor=balance_minor-200 WHERE id=clearing;
 UPDATE finance.accounts SET balance_minor=balance_minor+200 WHERE id=acc;
 UPDATE commerce.orders SET status='ready' WHERE id=oid;
 SELECT revision INTO rev FROM commerce.orders WHERE id=oid;
 ASSERT fulfillment.transition(customer,oid,rev,'request',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=oid;
 ASSERT fulfillment.transition(captain,oid,rev,'claim',NULL)>0;
 IF (SELECT amount_minor FROM finance.cod_reservations WHERE order_id=oid) IS DISTINCT FROM 200::bigint THEN
   RAISE EXCEPTION 'reservation %, cash selected %, held %, task %',
    (SELECT amount_minor FROM finance.cod_reservations WHERE order_id=oid),
    finance.platform_cash_selected(oid),finance.mixed_wallet_held(oid),
    (SELECT stage FROM fulfillment.deliveries WHERE order_id=oid);
 END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=oid;
 ASSERT fulfillment.transition(merchant,oid,rev,'authorize',store)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=oid;
 ASSERT fulfillment.transition(captain,oid,rev,'pickup',NULL)>0;
 SELECT revision INTO rev FROM commerce.orders WHERE id=oid;
 ASSERT fulfillment.transition(customer,oid,rev,'receive',NULL)>0;
 ASSERT EXISTS (SELECT FROM jsonb_array_elements(finance.list_captain_cod_custody(captain)->'pendingOrders') p
   WHERE (p->>'orderId')::bigint=oid AND (p->>'totalMinor')::bigint=200);
 ASSERT finance.record_cod_collection(other,oid,gen_random_uuid())='404'::jsonb;
 receipt:=finance.record_cod_collection(captain,oid,collect_request);
 ASSERT receipt->>'status'='collected';
 ASSERT finance.record_cod_collection(captain,oid,collect_request)=receipt;
 ASSERT (SELECT amount_minor FROM finance.cod_custody WHERE order_id=oid)=200;
 ASSERT finance.order_payment_source(oid)='mixed';
 ASSERT finance.order_tender_for_party(customer,oid,NULL)->>'state'='cash_collected';
 ASSERT finance.settle_order_by_policy(customer,oid)=-2;
 settlement:=finance.settle_order_by_policy(op,oid);
 ASSERT settlement>0 AND finance.settle_order_by_policy(op,oid)=settlement;
 ASSERT finance.read_order_payment_attempt(customer,oid,hold_request)->>'state'='settled';
 ASSERT finance.order_tender_for_party(customer,oid,NULL)->>'state'='settled';
 ASSERT (SELECT sum(amount_minor) FROM finance.postings WHERE entry_id=settlement)=0;
 ASSERT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=settlement AND a.owner_type='platform' AND a.account_kind='escrow' AND p.amount_minor=-300);
 ASSERT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=settlement AND a.owner_type='platform' AND a.account_kind='clearing' AND p.amount_minor=-200);
 ASSERT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=settlement AND a.owner_type='merchant' AND p.amount_minor=480);
 ASSERT (SELECT payment_status FROM commerce.customer_orders WHERE provider_subject=customer AND id=oid)='settled';
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT has_function_privilege('commerce.create_order_with_mixed_tender(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,boolean,double precision,double precision,bigint,bigint)','EXECUTE');
 ASSERT NOT has_function_privilege('finance.hold_mixed_order_payment(uuid,bigint,uuid,bigint,bigint,text)','EXECUTE');
 ASSERT NOT has_table_privilege('finance.order_tender_splits','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
