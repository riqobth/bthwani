\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (95301),(95302),(95303);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('95301000-0000-4000-8000-000000000001',95301),
 ('95302000-0000-4000-8000-000000000001',95302),
 ('95303000-0000-4000-8000-000000000001',95303);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (95302,95302,'active'),(95303,95303,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (95301,95301,'active');
DO $$
DECLARE owner_id uuid:='95302000-0000-4000-8000-000000000001';
 stranger uuid:='95303000-0000-4000-8000-000000000001';
 op uuid:='95301000-0000-4000-8000-000000000001';
 target bigint; result jsonb; live jsonb;
BEGIN
 target:=merchants.create_draft(owner_id,'95302000-0000-4000-8000-000000000002','متجر المعاينة');
 ASSERT merchants.save_draft(owner_id,target,1,'متجر المعاينة','مدينة','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,target,2,'publish','')=3;
 ASSERT promotions.preview_store_coupon(stranger,target,'DRAFT','خصم','percent_bps',3333,NULL,100,2,true,NULL,NULL,1000,'YER') IS NULL;
 ASSERT promotions.preview_store_coupon(op,target,'DRAFT','خصم','percent_bps',3333,NULL,100,2,true,NULL,NULL,1000,'YER') IS NULL;
 ASSERT promotions.preview_store_coupon(owner_id,target,'DRAFT','خصم','percent_bps',10001,NULL,0,NULL,true,NULL,NULL,1000,'YER')='400'::jsonb;
 ASSERT promotions.preview_store_coupon(owner_id,target,'DRAFT','خصم','percent_bps',3333,NULL,0,NULL,true,now(),now()-interval '1 day',1000,'YER')='400'::jsonb;
 result:=promotions.preview_store_coupon(owner_id,target,'DRAFT','خصم','percent_bps',3333,NULL,100,2,true,NULL,NULL,1000,'YER');
 ASSERT result->>'valid'='true' AND result->>'discountMinor'='333' AND result->>'finalSubtotalMinor'='667' AND result->>'fundingSource'='merchant';
 ASSERT NOT EXISTS(SELECT FROM promotions.coupons WHERE store_id=target);
 ASSERT promotions.preview_store_coupon(owner_id,target,'DRAFT','خصم','percent_bps',3333,NULL,100,2,true,NULL,NULL,99,'YER')->>'reason'='min_subtotal_not_met';
 ASSERT promotions.preview_store_coupon(owner_id,target,'DRAFT','خصم','fixed_minor',500,'YER',0,NULL,true,NULL,NULL,100,'USD')->>'reason'='currency_mismatch';
 ASSERT promotions.preview_store_coupon(owner_id,target,'DRAFT','خصم','fixed_minor',500,'YER',0,NULL,true,now()+interval '1 day',NULL,100,'YER')->>'reason'='not_started';
 ASSERT promotions.preview_store_coupon(owner_id,target,'DRAFT','خصم','fixed_minor',500,'YER',0,NULL,true,NULL,now()-interval '1 day',100,'YER')->>'reason'='expired';
 PERFORM promotions.create_store_coupon(owner_id,target,'DRAFT','خصم','percent_bps',3333,NULL,100,2,true,NULL,NULL);
 live:=promotions.validate_store_coupon(target,'DRAFT',1000,'YER');
 ASSERT live=result;
 ASSERT promotions.preview_store_coupon(owner_id,target,'DRAFT','خصم','percent_bps',3333,NULL,100,2,true,NULL,NULL,1000,'YER')='409'::jsonb;
 ASSERT (SELECT redeemed_count FROM promotions.coupons WHERE store_id=target AND code='DRAFT')=0;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES (9530101,gen_random_uuid(),95303,target,'pending','YER',1000);
 ASSERT promotions.redeem_order_coupon(target,'DRAFT',9530101)=(result->>'discountMinor')::bigint;
 ASSERT (SELECT total_minor FROM commerce.orders WHERE id=9530101)=667;
 ASSERT promotions.release_order_coupon(9530101);
 ASSERT NOT promotions.release_order_coupon(9530101);
 ASSERT (SELECT redeemed_count FROM promotions.coupons WHERE store_id=target AND code='DRAFT')=0;
 ASSERT NOT has_function_privilege('scope_runtime','promotions.evaluate_coupon(promotions.coupons,bigint,text)','EXECUTE');
END;
$$;
ROLLBACK;
