-- Run after checkout_saleable_verify.sql in the disposable verification database.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(945001);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES('00000000-0000-4000-8000-000000945001',945001);
INSERT INTO operators.operators(id,person_id,state) VALUES(945001,945001,'active');
SET LOCAL session_replication_role=origin;
UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
 WHERE root_stock_id='00000000-0000-4000-8000-000000902006';
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 outsider uuid:='00000000-0000-4000-8000-000000902003';
 o bigint; v jsonb; key uuid:=gen_random_uuid(); photo bigint;
 op uuid:='00000000-0000-4000-8000-000000945001';
 img bytea:=decode('ffd8ff000102030405060708090a0b0c','hex');
BEGIN
 o:=commerce.create_order_on_stock_typed(customer,902002,key,ARRAY[902002::bigint],ARRAY[1],
  NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 IF o<=0 THEN RAISE EXCEPTION 'Product rating fixture checkout failed %',o; END IF;
 IF (SELECT catalog_product_id FROM commerce.order_items WHERE order_id=o AND item_id=902002) IS DISTINCT FROM 902003
  OR (SELECT catalog_variant_id FROM commerce.order_items WHERE order_id=o AND item_id=902002) IS DISTINCT FROM 902004
 THEN RAISE EXCEPTION 'Catalogue identity was not captured'; END IF;
 IF discovery.order_product_ratings(customer,o,902003,4,NULL)<>'409'::jsonb
  OR discovery.order_product_ratings(outsider,o,NULL,NULL,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Incomplete or unauthorized order was rateable'; END IF;
 -- Simulate completed fulfillment. Refunds do not change the completed order.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='completed' WHERE id=o;
 INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE VALUES(932031,'Other product',902002);
 INSERT INTO catalog.variants(id,product_id,label) OVERRIDING SYSTEM VALUE VALUES(932032,932031,'Other');
 UPDATE catalog.store_skus SET variant_id=932032 WHERE id='00000000-0000-4000-8000-000000902005';
 PERFORM set_config('session_replication_role','origin',true);
 v:=discovery.order_product_ratings(customer,o,NULL,NULL,NULL);
 IF v->'items'->0->>'productId' IS DISTINCT FROM '902003' OR jsonb_array_length(v->'items')<>1
  OR discovery.order_product_ratings(customer,o,932031,4,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Current offer mapping replaced the purchased identity'; END IF;
 v:=discovery.order_product_ratings(customer,o,902003,4,NULL);
 IF v->'items'->0->>'score' IS DISTINCT FROM '4' OR v->'items'->0->>'revision' IS DISTINCT FROM '1'
  OR discovery.order_product_ratings(customer,o,902003,4,NULL) IS DISTINCT FROM v
  OR discovery.order_product_ratings(customer,o,902003,3,NULL)<>'409'::jsonb
  OR discovery.order_product_ratings(outsider,o,902003,1,1)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Initial product rating or replay failed'; END IF;
 v:=discovery.product_review_photo(customer,o,902003,'customer','read',NULL,NULL,NULL,NULL,NULL,NULL);
 photo:=(v->>'reviewId')::bigint;
 IF photo IS NULL OR discovery.product_review_photo(outsider,o,902003,'customer','read',NULL,NULL,NULL,NULL,NULL,NULL)<>'404'::jsonb
  OR discovery.product_review_photo(customer,o,932031,'customer','read',NULL,NULL,NULL,NULL,NULL,NULL)<>'404'::jsonb
  OR discovery.product_review_photo(customer,o,902003,'customer','upload',gen_random_uuid(),0,1,img,NULL,false)<>'400'::jsonb
 THEN RAISE EXCEPTION 'Product photo ownership or consent failed'; END IF;
 key:=gen_random_uuid();
 v:=discovery.product_review_photo(customer,o,902003,'customer','upload',key,0,1,img,NULL,true);
 IF v->>'revision' IS DISTINCT FROM '1' OR v->>'published' IS DISTINCT FROM 'false'
  OR discovery.product_review_photo(customer,o,902003,'customer','upload',key,0,1,img,NULL,true) IS DISTINCT FROM v
  OR discovery.product_review_photo(customer,photo,NULL,'operator','approve',gen_random_uuid(),1,1,NULL,'No',NULL)<>'404'::jsonb
  OR discovery.product_review_photo_image(op,photo,NULL,'operator','candidate',0) IS NOT NULL
  OR discovery.product_review_photo_image(op,photo,NULL,'operator','candidate',1) IS DISTINCT FROM img
 THEN RAISE EXCEPTION 'Product candidate or preview fence failed %',v; END IF;
 v:=discovery.product_review_photo(op,photo,NULL,'operator','approve',gen_random_uuid(),1,1,NULL,'Approved',NULL);
 IF v->>'revision' IS DISTINCT FROM '2' OR v->>'published' IS DISTINCT FROM 'true'
  OR discovery.product_review_photo_image(customer,o,902003,'customer','published',NULL) IS DISTINCT FROM img
 THEN RAISE EXCEPTION 'Product photo approval failed %',v; END IF;
 v:=discovery.product_review_photo(customer,o,902003,'customer','upload',gen_random_uuid(),2,1,img,NULL,true);
 IF v->>'revision' IS DISTINCT FROM '3' OR v->>'published' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Replacement hid publication'; END IF;
 v:=discovery.product_review_photo(customer,o,902003,'customer','remove',gen_random_uuid(),3,1,NULL,NULL,NULL);
 IF v->>'revision' IS DISTINCT FROM '4' OR v->>'candidate' IS DISTINCT FROM 'false'
  OR v->>'published' IS DISTINCT FROM 'false'
  OR discovery.product_review_photo(op,photo,NULL,'operator','approve',gen_random_uuid(),3,1,NULL,'Stale',NULL)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Product removal did not fence replacement'; END IF;
 v:=discovery.product_review_photo(customer,o,902003,'customer','upload',gen_random_uuid(),4,1,img,NULL,true);
 IF v->>'revision' IS DISTINCT FROM '5' THEN RAISE EXCEPTION 'Product reupload failed'; END IF;
 v:=discovery.order_product_ratings(customer,o,902003,2,1);
 IF v->'items'->0->>'revision' IS DISTINCT FROM '2'
  OR discovery.order_product_ratings(customer,o,902003,2,1) IS DISTINCT FROM v
  OR discovery.order_product_ratings(customer,o,902003,5,1)<>'409'::jsonb
  OR (SELECT score FROM discovery.product_rating_history WHERE order_id=o AND product_id=902003 AND revision=1) IS DISTINCT FROM 4
 THEN RAISE EXCEPTION 'Product rating edit or revision fence failed'; END IF;
 IF discovery.product_review_photo_image(op,photo,NULL,'operator','candidate',5) IS NOT NULL
  OR discovery.product_review_photo(op,photo,NULL,'operator','approve',gen_random_uuid(),5,1,NULL,'Stale',NULL)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Rating edit did not invalidate candidate'; END IF;
 v:=discovery.product_review_photo(customer,o,902003,'customer','upload',gen_random_uuid(),6,2,img,NULL,true);
 IF v->>'revision' IS DISTINCT FROM '7' THEN RAISE EXCEPTION 'New rating candidate failed %',v; END IF;
 v:=discovery.product_review_photo(op,photo,NULL,'operator','approve',gen_random_uuid(),7,2,NULL,'Approved',NULL);
 IF v->>'published' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'New product publication failed'; END IF;
 IF EXISTS(SELECT FROM discovery.store_ratings WHERE order_id=o)
 THEN RAISE EXCEPTION 'Product rating created a Store rating'; END IF;
 BEGIN
  UPDATE commerce.order_items SET catalog_product_id=932031 WHERE order_id=o;
  RAISE EXCEPTION 'Purchased product identity was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE catalog.store_skus SET variant_id=902004 WHERE id='00000000-0000-4000-8000-000000902005';
 PERFORM set_config('session_replication_role','origin',true);
 IF NOT catalog.offer_publicly_visible(902002) THEN RAISE EXCEPTION 'Product fixture is not public'; END IF;
 v:=discovery.offer_product_rating(902002);
 IF v->>'productId' IS DISTINCT FROM '902003' OR v->>'count' IS DISTINCT FROM '1'
  OR v->>'total' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Product aggregate failed %',v; END IF;
 v:=discovery.public_product_review_photos(902002,NULL);
 IF v->'items'->0->>'reviewId' IS DISTINCT FROM photo::text
  OR discovery.public_product_review_photo_image(902002,photo) IS DISTINCT FROM img
  OR discovery.public_product_review_photo_image(9223372036854775807,photo) IS NOT NULL
 THEN RAISE EXCEPTION 'Public product photo scope failed %',v; END IF;
 v:=discovery.product_review_photo(customer,o,902003,'customer','upload',gen_random_uuid(),8,2,img,NULL,true);
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(discovery.review_photo_takedowns(op,NULL)->'items') x
  WHERE x->>'kind'='product' AND x->>'reviewId'=photo::text)
  OR discovery.review_photo_takedowns(customer,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Product takedown queue failed'; END IF;
 key:=gen_random_uuid();
 v:=discovery.product_review_photo(op,photo,NULL,'operator','remove',key,9,2,NULL,'Policy removal',NULL);
 IF v->>'published' IS DISTINCT FROM 'false' OR v->>'candidate' IS DISTINCT FROM 'false'
  OR discovery.product_review_photo(op,photo,NULL,'operator','remove',key,9,2,NULL,'Policy removal',NULL) IS DISTINCT FROM v
  OR discovery.public_product_review_photo_image(902002,photo) IS NOT NULL
  OR discovery.offer_product_rating(902002)->>'count' IS DISTINCT FROM '1'
 THEN RAISE EXCEPTION 'Operator product photo takedown failed %',v; END IF;
 IF discovery.offer_product_rating(9223372036854775807)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unknown offer was public'; END IF;
END
$test$;
ROLLBACK;
