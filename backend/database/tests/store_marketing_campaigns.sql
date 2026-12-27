\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97811),(97812),(97813);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97811000-0000-4000-8000-000000000001',97811),
 ('97812000-0000-4000-8000-000000000001',97812),
 ('97813000-0000-4000-8000-000000000001',97813);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97812,97812,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (97813,97813,'active');
DO $$
DECLARE owner_id uuid:='97812000-0000-4000-8000-000000000001';
 other_id uuid:='97811000-0000-4000-8000-000000000001';
 operator_id uuid:='97813000-0000-4000-8000-000000000001';
 store bigint; coupon bigint; campaign bigint; result jsonb; begins timestamptz:=now()-interval '1 day';
 ends timestamptz:=now()+interval '1 day';
BEGIN
 store:=merchants.create_draft(owner_id,gen_random_uuid(),'متجر الحملة');
 IF to_regprocedure('merchants.save_categorized_draft(uuid,bigint,bigint,text,text,text,bigint,text)') IS NOT NULL THEN
  PERFORM merchants.save_categorized_draft(owner_id,store,1,'متجر الحملة','عدن','شارع',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');
 ELSE
  PERFORM merchants.save_draft(owner_id,store,1,'متجر الحملة','عدن','شارع','بقالة','submitted');
 END IF;
 PERFORM merchants.review_submission(operator_id,store,2,'publish','');
 coupon:=(promotions.create_store_coupon(owner_id,store,'MARKET10','خصم','percent_bps',1000,NULL,0,NULL,true,NULL,NULL)->>'id')::bigint;
 ASSERT promotions.store_campaigns(other_id,store) IS NULL;
 ASSERT promotions.create_campaign(other_id,store,coupon,'حملة',begins,ends,true) IS NULL;
 result:=promotions.create_campaign(owner_id,store,coupon,'حملة',begins,ends,false);
 campaign:=(result->>'id')::bigint;
 ASSERT result->>'revision'='1' AND NOT (result->>'featured')::boolean;
 ASSERT jsonb_array_length(promotions.public_store_campaigns(store))=1;
 ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(promotions.featured_campaigns()) v WHERE (v->>'id')::bigint=campaign);
 BEGIN
  PERFORM promotions.feature_campaign(operator_id,campaign,1,true);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 ASSERT promotions.update_store_campaign(other_id,store,campaign,1,false,true) IS NULL;
 result:=promotions.update_store_campaign(owner_id,store,campaign,1,true,true);
 ASSERT result->>'revision'='2';
 ASSERT promotions.feature_campaign(other_id,campaign,2,true) IS NULL;
 result:=promotions.feature_campaign(operator_id,campaign,2,true);
 ASSERT (result->>'featured')::boolean;
 ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(promotions.featured_campaigns()) v WHERE (v->>'id')::bigint=campaign);
 BEGIN
  PERFORM promotions.update_store_campaign(owner_id,store,campaign,2,false,true);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 result:=promotions.update_store_campaign(owner_id,store,campaign,3,true,false);
 ASSERT NOT (result->>'featured')::boolean;
 ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(promotions.featured_campaigns()) v WHERE (v->>'id')::bigint=campaign);
 result:=promotions.update_store_campaign(owner_id,store,campaign,4,false,false);
 ASSERT jsonb_array_length(promotions.public_store_campaigns(store))=0;
 ASSERT (promotions.validate_store_coupon(store,'MARKET10',1000,'YER')->>'valid')::boolean;
 ASSERT promotions.campaign_results(other_id,store,7) IS NULL;
 ASSERT promotions.operator_campaign_results(other_id,7) IS NULL;
 ASSERT jsonb_array_length(promotions.campaign_results(owner_id,store,7)->'rows')=0;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES (9781101,gen_random_uuid(),97811,store,'completed','YER',1000);
 PERFORM promotions.redeem_order_coupon(store,'MARKET10',9781101);
 result:=promotions.campaign_results(owner_id,store,7);
 ASSERT (result->'rows'->0->>'completedOrders')::bigint=1
  AND (result->'rows'->0->>'salesMinor')::bigint=900
  AND (result->'rows'->0->>'discountMinor')::bigint=100;
 ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(promotions.operator_campaign_results(operator_id,7)->'rows') v WHERE (v->>'campaignId')::bigint=campaign);
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','promotions.campaigns','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege('scope_runtime','promotions.campaign_results_data(bigint,integer)','EXECUTE');
END $$;
ROLLBACK;
