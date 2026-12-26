-- Current-schema synthetic fixture. All effects roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people VALUES (98201),(98202),(98203),(98204);
INSERT INTO identity.identity_links
SELECT lpad(id::text,32,'0')::uuid,id FROM identity.people WHERE id BETWEEN 98201 AND 98204;
INSERT INTO operators.operators VALUES (98203,98203,'active');
INSERT INTO merchants.merchants VALUES (98202,98202,'active');
DO $$
DECLARE
 customer uuid:=lpad('98201',32,'0');
 merchant uuid:=lpad('98202',32,'0');
 operator_id uuid:=lpad('98203',32,'0');
 foreign_customer uuid:=lpad('98204',32,'0');
 city bigint; area bigint; store bigint; item bigint;
 cancelled bigint; rejected bigint; settled bigint; hold bigint; key uuid:=gen_random_uuid();
BEGIN
 city:=geography.create_city(operator_id,'YE','Hold replay city');
 area:=geography.create_service_area(operator_id,city,'Hold replay area');
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Hold replay fixture');
 ASSERT merchants.save_categorized_draft(merchant,store,1,'Hold replay fixture','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted')=2;
 ASSERT merchants.review_submission(operator_id,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'Fixture','piece',100,'YER',20,true);
 ASSERT finance.credit_customer_wallet(operator_id,98201,gen_random_uuid(),5000,'YER')>0;
 cancelled:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT cancelled>0;
 hold:=finance.hold_order_payment(customer,cancelled,key);
 ASSERT hold>0 AND finance.hold_order_payment(customer,cancelled,key)=hold;
 ASSERT finance.hold_order_payment(foreign_customer,cancelled,gen_random_uuid())=0;
 ASSERT commerce.cancel_customer_order(customer,cancelled,1)=2;
 ASSERT finance.hold_order_payment(customer,cancelled,key)=-1;
 ASSERT finance.hold_order_payment(customer,cancelled,gen_random_uuid())=-1;
 rejected:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT rejected>0 AND finance.hold_order_payment(customer,rejected,gen_random_uuid())>0;
 ASSERT commerce.transition_store_order(merchant,store,rejected,1,'reject')=2;
 ASSERT finance.hold_order_payment(customer,rejected,gen_random_uuid())=-1;
 settled:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
 ASSERT settled>0 AND finance.hold_order_payment(customer,settled,gen_random_uuid())>0;
 ASSERT commerce.transition_store_order(merchant,store,settled,1,'accept')=2;
 ASSERT commerce.transition_store_order(merchant,store,settled,2,'mark_ready')=3;
 ASSERT commerce.transition_store_order(merchant,store,settled,3,'complete')=4;
 ASSERT finance.settle_completed_order(merchant,store,settled,500)>0;
 ASSERT finance.hold_order_payment(customer,settled,gen_random_uuid())=-1;
 ASSERT (SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_hold:'||cancelled)=1;
 ASSERT (SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_release:'||cancelled)=1;
 ASSERT (SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_release:'||rejected)=1;
 ASSERT (SELECT count(*) FROM finance.journal_entries WHERE idempotency_key='order_settle:'||settled)=1;
 ASSERT NOT EXISTS (SELECT FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor)<>0);
END;
$$;
ROLLBACK;
