BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(932001),(932002),(932003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000932001',932001),
 ('00000000-0000-4000-8000-000000932002',932002),
 ('00000000-0000-4000-8000-000000932003',932003);
INSERT INTO operators.operators(id,person_id,state) VALUES(932003,932003,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(932002,932002,'active');
INSERT INTO merchants.stores(id,name) VALUES(932010,'Synthetic scores');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(932010,932002);
INSERT INTO merchants.store_availability(store_id) VALUES(932010);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
 VALUES(932010,'00000000-0000-4000-8000-000000932010','Synthetic scores','Aden','Test','published',now());
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(932101,'00000000-0000-4000-8000-000000932101',932001,932010,'completed','XTS',1000);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE c uuid:='00000000-0000-4000-8000-000000932001';
 outsider uuid:='00000000-0000-4000-8000-000000932002';
 op uuid:='00000000-0000-4000-8000-000000932003'; v jsonb; rid bigint;
BEGIN
 v:=discovery.order_store_rating(c,932101,4,NULL);
 IF v->>'score'<>'4' OR v->>'revision'<>'1' THEN RAISE EXCEPTION 'Initial rating failed'; END IF;
 PERFORM discovery.customer_review(c,932101,'Approved text');
 SELECT id INTO rid FROM discovery.store_reviews WHERE order_id=932101;
 PERFORM discovery.decide_review(op,rid,1,'published','Approved');
 IF discovery.order_store_rating(outsider,932101,2,1)<>'404'::jsonb THEN RAISE EXCEPTION 'Unauthorized score edit'; END IF;
 v:=discovery.order_store_rating(c,932101,2,1);
 IF v->>'score'<>'2' OR v->>'revision'<>'2'
 OR discovery.order_store_rating(c,932101,2,1) IS DISTINCT FROM v
 OR discovery.order_store_rating(c,932101,3,1)<>'409'::jsonb
 OR discovery.decide_review(op,rid,1,'published','Stale')<>'409'::jsonb
 OR discovery.public_reviews(932010,NULL)->'items'->0->>'score'<>'4'
 OR discovery.store_rating(932010)->>'total'<>'4'
 THEN RAISE EXCEPTION 'Score edit or publication protection failed'; END IF;
 IF discovery.decide_review(op,rid,3,'published','Approved edit')->>'state'<>'published'
 OR discovery.public_reviews(932010,NULL)->'items'->0->>'score'<>'2'
 OR discovery.store_rating(932010)->>'total'<>'2'
 THEN RAISE EXCEPTION 'Score approval failed'; END IF;
END
$test$;
ROLLBACK;
