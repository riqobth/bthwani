\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92801),(92802),(92803);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92801000-0000-4000-8000-000000000001',92801),
 ('92802000-0000-4000-8000-000000000001',92802),
 ('92803000-0000-4000-8000-000000000001',92803);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92802,92802,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (92803,92803,'active');
DO $$
DECLARE
 merchant uuid:='92802000-0000-4000-8000-000000000001';
 op uuid:='92803000-0000-4000-8000-000000000001';
 store_id bigint;
 preview jsonb;
 discount bigint;
BEGIN
 store_id:=merchants.create_draft(merchant,'92802000-0000-4000-8000-000000000002','متجر الاختبار');
 ASSERT merchants.save_draft(merchant,store_id,1,'متجر الاختبار','مدينة','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,store_id,2,'publish','')=3;
 PERFORM promotions.create_store_coupon(merchant,store_id,'MAXPCT','خصم اختباري','percent_bps',9999,NULL,0,NULL,true,NULL,NULL);
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES (9280101,'92801000-0000-4000-8000-000000000101',92801,store_id,'pending','YER',9007199254740991);
 preview:=promotions.validate_store_coupon(store_id,'MAXPCT',9007199254740991,'YER');
 ASSERT preview->>'valid'='true';
 ASSERT (preview->>'discountMinor')::bigint=9006298534815516;
 ASSERT (preview->>'finalSubtotalMinor')::bigint=900719925475;
 discount:=promotions.redeem_order_coupon(store_id,'MAXPCT',9280101);
 ASSERT discount=9006298534815516;
 ASSERT (SELECT total_minor FROM commerce.orders WHERE id=9280101)=900719925475;
 ASSERT (SELECT discount_minor FROM promotions.order_redemptions WHERE order_id=9280101)=discount;
 ASSERT promotions.percent_discount_minor(1,9999)=0;
 ASSERT promotions.percent_discount_minor(9007199254740991,10000)=9007199254740991;
 ASSERT NOT has_function_privilege('scope_runtime','promotions.percent_discount_minor(bigint,bigint)','EXECUTE');
END;
$$;
ROLLBACK;
