BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(931001),(931002),(931003),(931004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000931001',931001),
 ('00000000-0000-4000-8000-000000931002',931002),
 ('00000000-0000-4000-8000-000000931003',931003),
 ('00000000-0000-4000-8000-000000931004',931004);
INSERT INTO operators.operators(id,person_id,state) VALUES(931003,931003,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(931004,931004,'active');
INSERT INTO merchants.stores(id,name) VALUES(931010,'Synthetic reviews');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(931010,931004);
INSERT INTO identity.store_access_grants(store_id,person_id) VALUES(931010,931004);
INSERT INTO merchants.store_availability(store_id) VALUES(931010);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
 VALUES(931010,'00000000-0000-4000-8000-000000931010','Synthetic reviews','City','Address','published',now());
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(931101,'00000000-0000-4000-8000-000000931101',931001,931010,'completed','XTS',1000);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(931102,'00000000-0000-4000-8000-000000931102',931001,931010,'completed','XTS',1000);
INSERT INTO discovery.store_ratings(order_id,store_id,customer_id,score) VALUES(931101,931010,931001,4),(931102,931010,931001,5);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000931001';
 outsider uuid:='00000000-0000-4000-8000-000000931002';
 op uuid:='00000000-0000-4000-8000-000000931003';
 merchant uuid:='00000000-0000-4000-8000-000000931004';
 v jsonb; rid bigint; second_id bigint; report_id bigint;
BEGIN
 v:=discovery.customer_review(customer,931101,'First text');
 SELECT id INTO rid FROM discovery.store_reviews WHERE order_id=931101;
 IF v->>'revision' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Initial review failed'; END IF;
 v:=discovery.decide_review(op,rid,1,'published','Approved');
 IF v->>'state' IS DISTINCT FROM 'published' OR v->>'revision' IS DISTINCT FROM '2'
 OR discovery.decide_review(op,rid,1,'published','Approved') IS DISTINCT FROM v
 THEN RAISE EXCEPTION 'Initial decision or replay failed'; END IF;
 IF discovery.edit_customer_review(outsider,931101,2,'Other') IS DISTINCT FROM '404'::jsonb
 OR discovery.decide_review(outsider,rid,2,'published','No') IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Review authorization failed'; END IF;
 v:=discovery.edit_customer_review(customer,931101,2,'Second text');
 IF v->>'revision' IS DISTINCT FROM '3' OR v->>'state' IS DISTINCT FROM 'pending'
 OR discovery.edit_customer_review(customer,931101,2,'Second text') IS DISTINCT FROM v
 OR discovery.edit_customer_review(customer,931101,2,'Concurrent text') IS DISTINCT FROM '409'::jsonb
 OR discovery.decide_review(op,rid,2,'published','Stale') IS DISTINCT FROM '409'::jsonb
 OR discovery.public_reviews(931010,NULL)->'items'->0->>'body' IS DISTINCT FROM 'First text'
 THEN RAISE EXCEPTION 'Review edit or published snapshot failed'; END IF;
 v:=discovery.decide_review(op,rid,3,'rejected','Rejected');
 IF v->>'state' IS DISTINCT FROM 'rejected' OR v->>'revision' IS DISTINCT FROM '4'
 OR discovery.public_reviews(931010,NULL)->'items'->0->>'body' IS DISTINCT FROM 'First text'
 THEN RAISE EXCEPTION 'Rejected edit changed publication'; END IF;
 v:=discovery.edit_customer_review(customer,931101,4,'Third text');
 IF v->>'revision' IS DISTINCT FROM '5' THEN RAISE EXCEPTION 'Review revision failed'; END IF;
 v:=discovery.decide_review(op,rid,5,'published','Approved');
 IF v->>'revision' IS DISTINCT FROM '6' OR v->>'state' IS DISTINCT FROM 'published'
 OR discovery.public_reviews(931010,NULL)->'items'->0->>'body' IS DISTINCT FROM 'Third text'
 OR discovery.review_lifecycle(merchant,rid,931010,5,'reply','Stale') IS DISTINCT FROM '409'::jsonb
 OR discovery.review_lifecycle(op,rid,0,5,'remove','Stale') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Review replacement or stale action guard failed'; END IF;
 v:=discovery.review_lifecycle(merchant,rid,931010,6,'reply','Thank you');
 IF v->>'reply' IS DISTINCT FROM 'Thank you' OR discovery.public_reviews(931010,NULL)->'items'->0->>'reply' IS DISTINCT FROM 'Thank you'
 THEN RAISE EXCEPTION 'Merchant reply not published'; END IF;
 v:=discovery.review_lifecycle(merchant,rid,931010,6,'report','Needs review');
 report_id:=(discovery.review_report_queue(op,NULL)->'items'->0->>'id')::bigint;
 IF v->>'reported' IS DISTINCT FROM 'true' OR report_id IS NULL
 OR discovery.review_report_queue(op,NULL)->'items'->0->>'report' IS DISTINCT FROM 'Needs review'
 OR discovery.review_lifecycle(outsider,rid,931010,6,'report','No') IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Merchant report or authorization failed'; END IF;
 v:=discovery.edit_customer_review(customer,931101,6,'Pending text');
 IF v->>'revision' IS DISTINCT FROM '7' THEN RAISE EXCEPTION 'Pending edit failed'; END IF;
 v:=discovery.review_lifecycle(op,rid,0,7,'remove','Policy violation');
 IF v->>'state' IS DISTINCT FROM 'pending' OR v->>'revision' IS DISTINCT FROM '8'
 OR discovery.public_reviews(931010,NULL)->'items' IS DISTINCT FROM '[]'::jsonb
 OR discovery.review_lifecycle(op,rid,0,7,'remove','Policy violation') IS DISTINCT FROM v
 THEN RAISE EXCEPTION 'Removal or replay failed'; END IF;
 IF discovery.review_report_queue(op,NULL)->'items'->0->>'body' IS DISTINCT FROM 'Third text'
 OR discovery.review_report_queue(outsider,NULL) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Historical report visibility or authorization failed'; END IF;
 v:=discovery.resolve_review_report(op,report_id,'Reviewed');
 IF v->>'resolution' IS DISTINCT FROM 'Reviewed'
 OR discovery.resolve_review_report(op,report_id,'Reviewed') IS DISTINCT FROM v
 OR discovery.resolve_review_report(op,report_id,'Different') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Report resolution or replay failed'; END IF;
 v:=discovery.customer_review(customer,931102,'Withdraw this');
 SELECT id INTO second_id FROM discovery.store_reviews WHERE order_id=931102;
 v:=discovery.review_lifecycle(customer,931102,0,1,'withdraw','');
 IF v->>'state' IS DISTINCT FROM 'withdrawn' OR discovery.decide_review(op,second_id,1,'published','Stale') IS DISTINCT FROM '409'::jsonb
 OR discovery.review_lifecycle(customer,931102,0,1,'withdraw','') IS DISTINCT FROM v
 THEN RAISE EXCEPTION 'Customer withdrawal failed'; END IF;
END
$test$;
ROLLBACK;
