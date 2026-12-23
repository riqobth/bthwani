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
DECLARE
 owner_id uuid:='97812000-0000-4000-8000-000000000001';
 operator_id uuid:='97813000-0000-4000-8000-000000000001';
 store bigint; coupon bigint; campaign bigint; result jsonb;
 ends timestamptz:=now()+interval '1 day';
BEGIN
 store:=merchants.create_draft(owner_id,gen_random_uuid(),'متجر الحملة');
 ASSERT merchants.set_marketplace_consent(owner_id,store,1,true)=2;
 PERFORM merchants.save_draft(owner_id,store,1,'متجر الحملة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(operator_id,store,2,'publish','');
 coupon:=(promotions.create_store_coupon(owner_id,store,'MARKET10','خصم','percent_bps',1000,NULL,0,NULL,true,NULL,NULL)->>'id')::bigint;
 result:=promotions.create_campaign(owner_id,store,coupon,'حملة',now()-interval '1 day',ends,true);
 campaign:=(result->>'id')::bigint;
 PERFORM promotions.feature_campaign(operator_id,campaign,1,true);
 UPDATE promotions.coupons SET expires_at=now()+interval '2 hours' WHERE id=coupon;
 ASSERT (SELECT (v->>'endsAt')::timestamptz FROM jsonb_array_elements(promotions.featured_campaigns()) v
         WHERE (v->>'id')::bigint=campaign)=now()+interval '2 hours';
 ASSERT (SELECT (v->>'endsAt')::timestamptz FROM jsonb_array_elements(promotions.public_store_campaigns(store)) v
         WHERE (v->>'id')::bigint=campaign)=now()+interval '2 hours';
 UPDATE promotions.coupons SET expires_at=NULL WHERE id=coupon;
 ASSERT (SELECT (v->>'endsAt')::timestamptz FROM jsonb_array_elements(promotions.featured_campaigns()) v
         WHERE (v->>'id')::bigint=campaign)=ends;
 UPDATE promotions.coupons SET active=false WHERE id=coupon;
 ASSERT NOT EXISTS (SELECT FROM jsonb_array_elements(promotions.featured_campaigns()) v WHERE (v->>'id')::bigint=campaign);
 ASSERT jsonb_array_length(promotions.public_store_campaigns(store))=0;
END $$;
ROLLBACK;
