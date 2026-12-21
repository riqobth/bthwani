\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92811),(92812),(92813);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92811000-0000-4000-8000-000000000001',92811),
 ('92812000-0000-4000-8000-000000000001',92812),
 ('92813000-0000-4000-8000-000000000001',92813);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (92812,92812,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (92813,92813,'active');
DO $$
DECLARE customer uuid:='92811000-0000-4000-8000-000000000001';
 merchant uuid:='92812000-0000-4000-8000-000000000001';
 op uuid:='92813000-0000-4000-8000-000000000001';
 store bigint; coupon bigint; result jsonb; begins timestamptz:=clock_timestamp()+interval '1 day';
 ends timestamptz:=clock_timestamp()+interval '2 days';
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر الموعد');
 PERFORM merchants.save_draft(merchant,store,1,'متجر الموعد','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 coupon:=(promotions.create_store_coupon(merchant,store,'EDIT10','خصم','percent_bps',1000,NULL,0,NULL,true,NULL,NULL)->>'id')::bigint;
 ASSERT promotions.set_store_coupon_schedule(customer,store,coupon,1,begins,ends) IS NULL;
 BEGIN
  PERFORM promotions.set_store_coupon_schedule(merchant,store,coupon,1,ends,begins);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 result:=promotions.set_store_coupon_schedule(merchant,store,coupon,1,begins,ends);
 ASSERT result->>'revision'='2' AND (result->>'startsAt')::timestamptz=begins;
 BEGIN
  PERFORM promotions.set_store_coupon_schedule(merchant,store,coupon,1,NULL,NULL);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 PERFORM promotions.set_store_coupon_schedule(merchant,store,coupon,2,NULL,NULL);
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES (9281101,gen_random_uuid(),92811,store,'pending','YER',1000);
 PERFORM promotions.redeem_order_coupon(store,'EDIT10',9281101);
 PERFORM promotions.release_order_coupon(9281101);
 BEGIN
  PERFORM promotions.set_store_coupon_schedule(merchant,store,coupon,4,NULL,ends);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 ASSERT (SELECT redeemed_count FROM promotions.coupons WHERE id=coupon)=0;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','promotions.coupons','SELECT,INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
