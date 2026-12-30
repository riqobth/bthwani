BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(944001),(944002),(944003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000944001',944001),
 ('00000000-0000-4000-8000-000000944002',944002),
 ('00000000-0000-4000-8000-000000944003',944003);
INSERT INTO operators.operators(id,person_id,state) VALUES(944003,944003,'active');
INSERT INTO merchants.stores(id,name) VALUES(944004,'Synthetic review store');
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 OVERRIDING SYSTEM VALUE VALUES(944005,'00000000-0000-4000-8000-000000944005',944001,944004,'completed','YER',100);
INSERT INTO discovery.store_ratings(order_id,store_id,customer_id,score) VALUES(944005,944004,944001,4);
INSERT INTO discovery.store_reviews(id,order_id,body) OVERRIDING SYSTEM VALUE VALUES(944006,944005,'First review');
INSERT INTO discovery.review_photo_subjects(store_review_id) VALUES(944006);
SET LOCAL session_replication_role=origin;
DO $$
DECLARE c uuid:='00000000-0000-4000-8000-000000944001'; other uuid:='00000000-0000-4000-8000-000000944002';
 op uuid:='00000000-0000-4000-8000-000000944003'; key uuid:=gen_random_uuid();
 img bytea:=decode('ffd8ff000102030405060708090a0b0c','hex'); v jsonb; old jsonb; rev bigint;
BEGIN
 IF discovery.review_photo(other,944005,'customer','read',NULL,NULL,NULL,NULL,NULL)<>'404'::jsonb
 OR discovery.review_photo(c,944006,'operator','read',NULL,NULL,NULL,NULL,NULL)<>'404'::jsonb
 OR discovery.review_photo_image(other,944005,'customer','candidate',NULL) IS NOT NULL
 THEN RAISE EXCEPTION 'Unauthorized photo access'; END IF;
 v:=discovery.review_photo(c,944005,'customer','upload',key,0,1,img,NULL);
 IF v->>'revision' IS DISTINCT FROM '1' OR v->>'canApprove' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Pending upload failed %',v; END IF;
 IF discovery.review_photo(c,944005,'customer','upload',key,0,1,img,NULL) IS DISTINCT FROM v
 OR discovery.review_photo(c,944005,'customer','upload',key,0,1,decode('ffd8ff101112131415161718191a1b1c','hex'),NULL)<>'409'::jsonb
 OR discovery.review_photo(op,944006,'operator','approve',gen_random_uuid(),1,1,NULL,'Approved')<>'409'::jsonb
 OR discovery.review_photo_image(c,944005,'customer','candidate',NULL) IS DISTINCT FROM img
 OR discovery.review_photo_image(other,944005,'customer','candidate',NULL) IS NOT NULL
 OR discovery.review_photo_image(NULL,944006,'public','published',NULL) IS NOT NULL
 THEN RAISE EXCEPTION 'Pending privacy or replay failed'; END IF;
 v:=discovery.decide_review(op,944006,1,'published','Text approved');
 IF v->>'revision' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Text approval failed %',v; END IF;
 IF discovery.review_photo(c,944005,'customer','upload',key,0,1,img,NULL)->>'revision' IS DISTINCT FROM '1'
 THEN RAISE EXCEPTION 'Accepted upload replay failed after text approval'; END IF;
 v:=discovery.review_photo(op,944006,'operator','read',NULL,NULL,NULL,NULL,NULL);
 IF v->>'canApprove' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Photo not ready %',v; END IF;
 key:=gen_random_uuid();
 v:=discovery.review_photo(op,944006,'operator','approve',key,1,2,NULL,'Photo approved');
 IF v->>'revision' IS DISTINCT FROM '2' OR v->>'published' IS DISTINCT FROM 'true'
 OR discovery.review_photo(op,944006,'operator','approve',key,1,2,NULL,'Photo approved') IS DISTINCT FROM v
 OR discovery.review_photo_image(c,944005,'customer','published',NULL) IS DISTINCT FROM img
 THEN RAISE EXCEPTION 'Photo approval failed %',v; END IF;
 v:=discovery.edit_customer_review(c,944005,2,'Edited review');
 IF v->>'revision' IS DISTINCT FROM '3' OR discovery.review_photo_image(c,944005,'customer','published',NULL) IS DISTINCT FROM img
 THEN RAISE EXCEPTION 'Pending edit hid publication %',v; END IF;
 v:=discovery.review_photo(c,944005,'customer','upload',gen_random_uuid(),2,3,img,NULL);
 IF v->>'revision' IS DISTINCT FROM '3' THEN RAISE EXCEPTION 'Replacement upload failed %',v; END IF;
 v:=discovery.decide_review(op,944006,3,'rejected','Text rejected');
 IF v->>'revision' IS DISTINCT FROM '4' OR discovery.review_photo_image(c,944005,'customer','candidate',NULL) IS NOT NULL
 OR discovery.review_photo_image(c,944005,'customer','published',NULL) IS DISTINCT FROM img
 THEN RAISE EXCEPTION 'Rejected edit changed publication %',v; END IF;
 v:=discovery.edit_customer_review(c,944005,4,'Revised review');
 v:=discovery.review_photo(c,944005,'customer','upload',gen_random_uuid(),4,5,img,NULL);
 IF v->>'revision' IS DISTINCT FROM '5' THEN RAISE EXCEPTION 'New candidate failed %',v; END IF;
 v:=discovery.decide_review(op,944006,5,'published','New text approved');
 IF discovery.review_photo_image(c,944005,'customer','published',NULL) IS NOT NULL
 OR discovery.review_photo_image(op,944006,'operator','candidate',6) IS DISTINCT FROM img
 THEN RAISE EXCEPTION 'Publication replacement failed'; END IF;
 v:=discovery.review_photo(op,944006,'operator','approve',gen_random_uuid(),6,6,NULL,'New photo approved');
 IF v->>'revision' IS DISTINCT FROM '7' THEN RAISE EXCEPTION 'Second approval failed %',v; END IF;
 key:=gen_random_uuid();
 v:=discovery.review_photo(c,944005,'customer','remove',key,7,6,NULL,NULL);
 IF v->>'revision' IS DISTINCT FROM '8' OR v->>'published' IS DISTINCT FROM 'false'
 OR discovery.review_photo(c,944005,'customer','remove',key,7,6,NULL,NULL) IS DISTINCT FROM v
 OR discovery.review_photo(c,944005,'customer','upload','00000000-0000-4000-8000-000000944099',0,1,img,NULL)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Removal or stale replay failed %',v; END IF;
 v:=discovery.review_photo(c,944005,'customer','upload',gen_random_uuid(),8,6,img,NULL);
 v:=discovery.review_photo(op,944006,'operator','approve',gen_random_uuid(),9,6,NULL,'Approved');
 v:=discovery.review_photo(c,944005,'customer','upload',gen_random_uuid(),10,6,img,NULL);
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(discovery.review_photo_takedowns(op,NULL)->'items') x
  WHERE x->>'kind'='store' AND x->>'reviewId'='944006')
  OR discovery.review_photo_takedowns(c,NULL)<>'404'::jsonb THEN RAISE EXCEPTION 'Store takedown queue failed'; END IF;
 key:=gen_random_uuid();
 v:=discovery.review_photo(op,944006,'operator','remove',key,11,6,NULL,'Policy removal');
 IF v->>'revision' IS DISTINCT FROM '12' OR v->>'published' IS DISTINCT FROM 'false' OR v->>'candidate' IS DISTINCT FROM 'false'
  OR discovery.review_photo(op,944006,'operator','remove',key,11,6,NULL,'Policy removal') IS DISTINCT FROM v
  OR discovery.review_photo_image(NULL,944006,'public','published',NULL) IS NOT NULL
 THEN RAISE EXCEPTION 'Operator store photo takedown failed %',v; END IF;
 v:=discovery.review_photo(c,944005,'customer','upload',gen_random_uuid(),12,6,img,NULL);
 IF v->>'revision' IS DISTINCT FROM '13' OR v->>'candidate' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Upload before withdrawal failed: %',v; END IF;
 v:=discovery.review_lifecycle(c,944005,NULL,6,'withdraw',NULL);
 IF v->>'state' IS DISTINCT FROM 'withdrawn' OR discovery.review_photo_image(c,944005,'customer','candidate',NULL) IS NOT NULL
 OR discovery.review_photo_image(op,944006,'operator','candidate',NULL) IS NOT NULL
 OR discovery.review_photo_image(NULL,944006,'public','published',NULL) IS NOT NULL
 THEN RAISE EXCEPTION 'Withdrawal did not clear photo %',v; END IF;
 IF EXISTS(SELECT FROM discovery.review_photos p JOIN discovery.review_photo_subjects s ON s.id=p.subject_id WHERE s.store_review_id=944006 AND (p.candidate IS NOT NULL OR p.published IS NOT NULL))
 THEN RAISE EXCEPTION 'Withdrawn bytes retained'; END IF;
END $$;
ROLLBACK;
