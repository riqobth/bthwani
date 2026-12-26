-- Fenced payment and historical replay. All effects roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people VALUES (98301),(98302),(98303),(98304);
INSERT INTO identity.identity_links
SELECT lpad(id::text,32,'0')::uuid,id FROM identity.people WHERE id BETWEEN 98301 AND 98304;
INSERT INTO operators.operators VALUES (98303,98303,'active');
INSERT INTO merchants.merchants VALUES (98302,98302,'active');
DO $$
DECLARE
 customer uuid:=lpad('98301',32,'0'); merchant uuid:=lpad('98302',32,'0');
 operator_id uuid:=lpad('98303',32,'0'); other uuid:=lpad('98304',32,'0');
 city bigint; area bigint; store bigint; item bigint; first_order bigint; second_order bigint; settled_order bigint;
 legacy_order bigint; changed_order bigint; hold bigint; legacy_hold bigint; key uuid:=gen_random_uuid();
 settle_key uuid:=gen_random_uuid(); legacy_key uuid:=gen_random_uuid(); attempt jsonb;
BEGIN
 city:=geography.create_city(operator_id,'YE','Payment terms city');
 area:=geography.create_service_area(operator_id,city,'Payment terms area');
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Payment terms fixture');
 ASSERT merchants.save_categorized_draft(merchant,store,1,'Payment terms fixture','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted')=2;
 ASSERT merchants.review_submission(operator_id,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'Fixture','piece',100,'YER',20,true);
 ASSERT finance.credit_customer_wallet(operator_id,98301,gen_random_uuid(),5000,'YER')>0;
 first_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 second_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 settled_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 legacy_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 changed_order:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT first_order>0 AND second_order>0 AND settled_order>0 AND legacy_order>0 AND changed_order>0;
 -- Every failure occurs before any hold or balance change.
 ASSERT finance.hold_order_payment_fenced(other,first_order,key,1,100,'YER')=0;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,NULL,1,100,'YER')=-1;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,key,2,100,'YER')=-1;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,key,1,101,'YER')=-1;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,key,1,100,'USD')=-1;
 UPDATE commerce.orders SET revision=revision+1 WHERE id=changed_order;
 ASSERT finance.hold_order_payment_fenced(customer,changed_order,gen_random_uuid(),1,100,'YER')=-1;
 ASSERT NOT EXISTS (SELECT FROM finance.journal_entries WHERE reference_type='order_hold'
   AND reference_id IN (first_order,second_order,settled_order,legacy_order,changed_order));
 hold:=finance.hold_order_payment_fenced(customer,first_order,key,1,100,'YER');
 ASSERT hold>0;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,key,1,100,'YER')=hold;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,key,2,100,'YER')=-1;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,key,1,101,'YER')=-1;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,key,1,100,'USD')=-1;
 ASSERT finance.hold_order_payment_fenced(customer,first_order,gen_random_uuid(),1,100,'YER')=-1;
 ASSERT finance.hold_order_payment_fenced(customer,second_order,key,1,100,'YER')=-1;
 ASSERT finance.read_active_order_payment(customer,first_order,key)=hold;
 ASSERT finance.read_active_order_payment(customer,first_order,gen_random_uuid())=-1;
 ASSERT finance.read_active_order_payment(customer,second_order,key)=-1;
 ASSERT finance.read_active_order_payment(customer,second_order,gen_random_uuid())=-1;
 ASSERT finance.read_active_order_payment(other,first_order,key)=0;
 ASSERT finance.read_order_payment_attempt(other,first_order,key)='404'::jsonb;
 attempt:=finance.read_order_payment_attempt(customer,first_order,key);
 ASSERT attempt->>'state'='held' AND (attempt->>'holdEntryId')::bigint=hold;
 ASSERT attempt->'terms'=jsonb_build_object('revision','1','totalMinor',100,'currency','YER');
 ASSERT finance.read_order_payment_attempt(customer,second_order,key)->>'state'='absent';
 ASSERT commerce.cancel_customer_order(customer,first_order,1)=2;
 ASSERT finance.read_order_payment_attempt(customer,first_order,key)->>'state'='released';
 ASSERT finance.hold_order_payment_fenced(customer,first_order,key,1,100,'YER')=-1;
 ASSERT finance.read_active_order_payment(customer,first_order,key)=-1;
 ASSERT finance.hold_order_payment_fenced(customer,settled_order,settle_key,1,100,'YER')>0;
 ASSERT commerce.transition_store_order(merchant,store,settled_order,1,'accept')=2;
 ASSERT commerce.transition_store_order(merchant,store,settled_order,2,'mark_ready')=3;
 ASSERT commerce.transition_store_order(merchant,store,settled_order,3,'complete')=4;
 ASSERT finance.settle_completed_order(merchant,store,settled_order,500)>0;
 ASSERT finance.read_order_payment_attempt(customer,settled_order,settle_key)->>'state'='settled';
 ASSERT finance.hold_order_payment_fenced(customer,settled_order,settle_key,1,100,'YER')=-1;
 -- Simulate a hold committed before this migration. Its request ID is unknown.
 legacy_hold:=finance.hold_order_payment(customer,legacy_order,legacy_key);
 ASSERT legacy_hold>0 AND finance.read_active_order_payment(customer,legacy_order,legacy_key)=legacy_hold;
 ASSERT finance.read_order_payment_attempt(customer,legacy_order,legacy_key)->>'state'='absent';
 ASSERT finance.hold_order_payment_fenced(customer,legacy_order,legacy_key,1,100,'YER')=-1;
 ASSERT finance.read_active_order_payment(customer,legacy_order,key)=-1;
 ASSERT NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key='order_hold:'||second_order::text);
 ASSERT (SELECT count(*) FROM finance.order_payment_attempts WHERE order_id IN (first_order,second_order,settled_order,legacy_order,changed_order))=2;
 BEGIN
   UPDATE finance.order_payment_attempts SET amount_minor=101 WHERE request_id=key;
   RAISE EXCEPTION 'Expected immutable payment attempt';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
   DELETE FROM finance.order_payment_attempts WHERE request_id=key;
   RAISE EXCEPTION 'Expected immutable payment attempt';
 EXCEPTION WHEN check_violation THEN NULL; END;
 ASSERT NOT EXISTS (SELECT FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0);
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT NOT has_function_privilege('finance.hold_order_payment(uuid,bigint,uuid)','EXECUTE');
 ASSERT has_function_privilege('finance.hold_order_payment_fenced(uuid,bigint,uuid,bigint,bigint,text)','EXECUTE');
 ASSERT has_function_privilege('finance.read_active_order_payment(uuid,bigint,uuid)','EXECUTE');
 ASSERT has_function_privilege('finance.read_order_payment_attempt(uuid,bigint,uuid)','EXECUTE');
 ASSERT NOT has_table_privilege('finance.order_payment_attempts','INSERT');
 ASSERT NOT has_table_privilege('finance.order_payment_attempts','UPDATE');
 ASSERT NOT has_table_privilege('finance.order_payment_attempts','SELECT');
END;
$$;
RESET ROLE;
ROLLBACK;
