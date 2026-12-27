\set ON_ERROR_STOP on
BEGIN;
INSERT INTO identity.people(id) VALUES (98311),(98312),(98313);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('98311000-0000-4000-8000-000000000001',98311),
 ('98312000-0000-4000-8000-000000000001',98312),
 ('98313000-0000-4000-8000-000000000001',98313);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (98312,98312,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (98313,98313,'active');
DO $$
DECLARE store bigint; coupon jsonb; category bigint;
BEGIN
 store:=merchants.create_draft('98312000-0000-4000-8000-000000000001',gen_random_uuid(),'متجر التزامن');
 SELECT id INTO STRICT category FROM merchants.discovery_categories
 WHERE destination='stores' AND active ORDER BY id LIMIT 1;
 PERFORM merchants.save_categorized_draft('98312000-0000-4000-8000-000000000001',store,1,'متجر التزامن','عدن','شارع',category,'submitted');
 PERFORM merchants.review_submission('98313000-0000-4000-8000-000000000001',store,2,'publish','');
 coupon:=promotions.create_store_coupon('98312000-0000-4000-8000-000000000001',store,'LASTUSE','خصم اختباري','fixed_minor',125,'YER',0,1,true,NULL,NULL);
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 SELECT id,gen_random_uuid(),98311,store,'pending','YER',1000 FROM (VALUES(9831101),(9831102),(9831103)) ids(id);
END;
$$;
COMMIT;
