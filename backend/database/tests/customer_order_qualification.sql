\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?qualification_concurrency}
SET LOCAL bthwani.qualification_concurrency='on';
\endif
-- Synthetic accounts and real order/ledger transitions, rolled back together.
INSERT INTO identity.people VALUES (98101),(98102),(98103),(98104);
INSERT INTO identity.identity_links
SELECT lpad(id::text,32,'0')::uuid,id FROM identity.people WHERE id BETWEEN 98101 AND 98104;
INSERT INTO operators.operators VALUES (98103,98103,'active');
INSERT INTO merchants.merchants VALUES (98102,98102,'active');
DO $$
DECLARE
 customer uuid:=lpad('98101',32,'0');
 merchant uuid:=lpad('98102',32,'0');
 operator_id uuid:=lpad('98103',32,'0');
 other uuid:=lpad('98104',32,'0');
 oid bigint; first_order bigint; receipt bigint; store bigint; item bigint; city bigint; area bigint;
BEGIN
 ASSERT NOT has_function_privilege('scope_runtime','finance.order_payment_source(bigint)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','finance.has_verified_order_payment(bigint)','EXECUTE');
 ASSERT commerce.customer_order_qualification(customer)='{"verifiedSuccessfulOrderCount":0,"requiresReview":false}'::jsonb;
 ASSERT commerce.customer_order_qualification(gen_random_uuid()) IS NULL;
 city:=geography.create_city(operator_id,'YE','Qualification city');
 area:=geography.create_service_area(operator_id,city,'Qualification area');
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Qualification fixture');
 ASSERT merchants.save_draft(merchant,store,1,'Qualification fixture','City','Street','Food','submitted')=2;
 ASSERT merchants.review_submission(operator_id,store,2,'publish','')=3;
 ASSERT merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area])=2;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'Fixture','piece',100,'YER',20,true);
 ASSERT finance.credit_customer_wallet(operator_id,98101,gen_random_uuid(),5000,'YER')>0;
 FOR i IN 1..3 LOOP
   oid:=commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
   ASSERT oid>0;
   IF i=1 THEN first_order:=oid; END IF;
   ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid())>0;
   ASSERT commerce.transition_store_order(merchant,store,oid,1,'accept')=2;
   ASSERT commerce.transition_store_order(merchant,store,oid,2,'mark_ready')=3;
   ASSERT commerce.transition_store_order(merchant,store,oid,3,'complete')=4;
   -- Commit one unsettled order only in the disposable concurrency verifier.
   IF current_setting('bthwani.qualification_concurrency',true)='on' THEN RETURN; END IF;
   IF i=1 THEN
     ASSERT commerce.customer_order_qualification(customer)='{"verifiedSuccessfulOrderCount":0,"requiresReview":true}'::jsonb;
   END IF;
   receipt:=finance.settle_completed_order(merchant,store,oid,500);
   ASSERT receipt>0 AND finance.settle_completed_order(merchant,store,oid,500)=receipt;
   ASSERT commerce.customer_order_qualification(customer)->>'verifiedSuccessfulOrderCount'=i::text;
   ASSERT commerce.customer_order_qualification(customer)->>'requiresReview'='false';
 END LOOP;
 ASSERT commerce.customer_order_qualification(other)='{"verifiedSuccessfulOrderCount":0,"requiresReview":false}'::jsonb;
 PERFORM commerce.request_after_delivery_review(customer,first_order,'damaged_item');
 ASSERT commerce.customer_order_qualification(customer)='{"verifiedSuccessfulOrderCount":3,"requiresReview":false}'::jsonb;
 -- An uncompleted order never changes qualification.
 ASSERT commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet')>0;
 ASSERT commerce.customer_order_qualification(customer)='{"verifiedSuccessfulOrderCount":3,"requiresReview":false}'::jsonb;
END;
$$;
\if :{?qualification_concurrency}
COMMIT;
\else
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT commerce.customer_order_qualification(lpad('98101',32,'0')::uuid)='{"verifiedSuccessfulOrderCount":3,"requiresReview":false}'::jsonb;
END; $$;
RESET ROLE;
-- Corrupted evidence must not be counted even when the order says completed.
UPDATE finance.journal_entries SET currency='USD'
WHERE idempotency_key=(SELECT 'order_settle:'||id::text FROM commerce.orders
 WHERE customer_person_id=98101 AND status='completed' ORDER BY id LIMIT 1);
DO $$
BEGIN
 ASSERT commerce.customer_order_qualification(lpad('98101',32,'0')::uuid)=
   '{"verifiedSuccessfulOrderCount":2,"requiresReview":true}'::jsonb;
END;
$$;
ROLLBACK;
\endif
