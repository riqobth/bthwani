\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89691),(89692),(89693),(89694);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89691000-0000-4000-8000-000000000001',89691),
 ('89692000-0000-4000-8000-000000000001',89692),
 ('89693000-0000-4000-8000-000000000001',89693),
 ('89694000-0000-4000-8000-000000000001',89694);
INSERT INTO operators.operators(id,person_id,state) VALUES (89691,89691,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (89692,89692,'active');
DO $$
DECLARE
 op uuid:='89691000-0000-4000-8000-000000000001';
 owner uuid:='89692000-0000-4000-8000-000000000001';
 store bigint; draft bigint; empty_store bigint; cat bigint; result jsonb;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 SELECT (c->>'id')::bigint INTO cat FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) c
 WHERE c->>'destination'='stores' LIMIT 1;
 store:=merchants.create_draft(owner,gen_random_uuid(),'متجر التقييم');
 draft:=merchants.create_draft(owner,gen_random_uuid(),'متجر مسودة');
 empty_store:=merchants.create_draft(owner,gen_random_uuid(),'متجر بلا تقييم');
 ASSERT merchants.save_categorized_draft(owner,store,1,'متجر التقييم','عدن','شارع 1',cat,'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT merchants.save_categorized_draft(owner,empty_store,1,'متجر بلا تقييم','عدن','شارع 2',cat,'submitted')=2;
 ASSERT merchants.review_submission(op,empty_store,2,'publish','')=3;
 EXECUTE 'RESET ROLE';
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor) VALUES
 (896910001,gen_random_uuid(),89693,store,'completed','YER',10),
 (896910002,gen_random_uuid(),89693,store,'completed','YER',10),
 (896910003,gen_random_uuid(),89694,store,'completed','YER',10);
 INSERT INTO discovery.store_ratings(order_id,store_id,customer_id,score) VALUES
 (896910001,store,89693,1),(896910002,store,89693,4),(896910003,store,89694,5);
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 ASSERT NOT has_table_privilege('scope_runtime','discovery.store_ratings','SELECT');
 result:=discovery.store_rating(store);
 ASSERT result=jsonb_build_object('storeId',store,'count',3,'total',10,'counts',jsonb_build_array(1,0,0,1,1));
 ASSERT discovery.store_rating(empty_store)=jsonb_build_object('storeId',empty_store,'count',0,'total',0,'counts',jsonb_build_array(0,0,0,0,0));
 ASSERT discovery.store_rating(draft)='404'::jsonb;
END;
$$;
ROLLBACK;
