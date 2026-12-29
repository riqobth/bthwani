-- Run after migration on a disposable database. All changes roll back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (998501),(998502),(998503);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000998501',998501),
 ('00000000-0000-4000-8000-000000998503',998503);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (998502,998502,'active');
INSERT INTO merchants.stores(id,name) VALUES (998502,'Synthetic reminder store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (998502,998502);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
 VALUES (998502,'00000000-0000-4000-8000-000000998510','Synthetic reminder store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id) VALUES (998502);
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE VALUES (998504,'Synthetic item',998502);
INSERT INTO catalog.variants(id,product_id,label) OVERRIDING SYSTEM VALUE VALUES (998505,998504,'Unit');
INSERT INTO catalog.store_skus(id,variant_id,store_id) VALUES ('00000000-0000-4000-8000-000000998506',998505,998502);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
 VALUES ('00000000-0000-4000-8000-000000998507','00000000-0000-4000-8000-000000998506','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id,available)
 VALUES (998508,998502,'00000000-0000-4000-8000-000000998509','unit',100,'USD',
 '00000000-0000-4000-8000-000000998506','00000000-0000-4000-8000-000000998507',true);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000998501';
 outsider uuid:='00000000-0000-4000-8000-000000998503';
 key1 uuid:=gen_random_uuid(); key2 uuid:=gen_random_uuid(); key3 uuid:=gen_random_uuid();
 items jsonb:='[{"storeId":998502,"itemId":998508,"quantity":2}]';
 changed jsonb:='[{"storeId":998502,"itemId":998508,"quantity":3}]';
 r jsonb; delivered jsonb; reminder bigint;
BEGIN
 -- The reminder follows the same current orderability policy as checkout.
 IF notifications.basket_reminder_available_count(items)<>1 THEN
  RAISE EXCEPTION 'Initial offer is not orderable'; END IF;
 UPDATE catalog.store_items SET ordering_hours='[[],[],[],[],[],[],[]]'::jsonb WHERE id=998508;
 IF notifications.basket_reminder_available_count(items)<>0 THEN
  RAISE EXCEPTION 'Closed offer hours remained eligible'; END IF;
 UPDATE catalog.store_items SET ordering_hours=NULL WHERE id=998508;
 UPDATE merchants.store_availability SET accepting_orders=false WHERE store_id=998502;
 IF notifications.basket_reminder_available_count(items)<>0 THEN
  RAISE EXCEPTION 'Paused Store remained eligible'; END IF;
 UPDATE merchants.store_availability SET accepting_orders=true WHERE store_id=998502;
 IF notifications.pending_basket_reminder(customer)<>'null'::jsonb
  OR notifications.set_basket_reminder(customer,key1,false,items)<>'400'::jsonb
  OR notifications.set_basket_reminder(customer,key1,true,'[]')<>'400'::jsonb
  OR notifications.set_basket_reminder(customer,key1,true,'[{"storeId":998502,"itemId":998508,"quantity":2,"price":100}]')<>'400'::jsonb
  OR notifications.set_basket_reminder(customer,key1,true,'[{"storeId":998502,"itemId":998508,"quantity":2},{"storeId":998502,"itemId":998508,"quantity":2}]')<>'400'::jsonb
  OR notifications.set_basket_reminder(customer,key1,true,'[{"storeId":998502,"itemId":998508,"quantity":11}]')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Consent or item validation failed'; END IF;
 r:=notifications.set_basket_reminder(customer,key1,true,items);
 IF r->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Create failed: %',r; END IF;
 reminder:=(r->>'id')::bigint;
 IF notifications.set_basket_reminder(customer,key1,true,items)<>r
  OR notifications.set_basket_reminder(customer,key1,true,changed)<>'409'::jsonb
  OR notifications.set_basket_reminder(customer,key2,true,items)<>'409'::jsonb
  OR notifications.pending_basket_reminder(customer)<>r
  OR notifications.pending_basket_reminder(outsider)<>'null'::jsonb
  OR notifications.cancel_basket_reminder(outsider,reminder)<>'404'::jsonb
  OR notifications.reconcile_basket_reminder(outsider,reminder,items)<>'404'::jsonb
  OR notifications.read_basket_reminder(outsider,reminder)<>'404'::jsonb
  OR notifications.reconcile_basket_reminder(customer,reminder,changed)<>'409'::jsonb
  OR notifications.reconcile_basket_reminder(customer,reminder,items)<>r
 THEN RAISE EXCEPTION 'Replay, scope or due boundary failed'; END IF;
 r:=notifications.cancel_basket_reminder(customer,reminder);
 IF r->>'state'<>'cancelled' OR notifications.cancel_basket_reminder(customer,reminder)<>r
  OR notifications.set_basket_reminder(customer,key1,true,items)<>r
  OR notifications.reconcile_basket_reminder(customer,reminder,items)<>r
  OR notifications.reconcile_basket_reminder(customer,reminder,changed)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Cancellation or terminal replay failed'; END IF;
 r:=notifications.set_basket_reminder(customer,key2,true,items);
 reminder:=(r->>'id')::bigint;
 UPDATE notifications.basket_reminders SET created_at=created_at-interval '2 days',due_at=due_at-interval '2 days' WHERE id=reminder;
 -- Price changes do not create a price guarantee or stop current review.
 UPDATE catalog.store_items SET price_minor=125 WHERE id=998508;
 delivered:=notifications.reconcile_basket_reminder(customer,reminder,items);
 IF delivered->>'state' IS DISTINCT FROM 'delivered' OR delivered ? 'price'
  OR notifications.reconcile_basket_reminder(customer,reminder,items)<>delivered
  OR notifications.cancel_basket_reminder(customer,reminder)<>delivered
  OR notifications.basket_reminder_history(customer,NULL)->'items'->0<>delivered
  OR notifications.basket_reminder_history(outsider,NULL)->'items'<>'[]'::jsonb
 THEN RAISE EXCEPTION 'Delivery or history failed: %',delivered; END IF;
 r:=notifications.read_basket_reminder(customer,reminder);
 IF r->>'read' IS DISTINCT FROM 'true' OR notifications.read_basket_reminder(customer,reminder)<>r
 THEN RAISE EXCEPTION 'Read replay failed'; END IF;
 r:=notifications.set_basket_reminder(customer,key3,true,items);
 reminder:=(r->>'id')::bigint;
 UPDATE notifications.basket_reminders SET created_at=created_at-interval '2 days',due_at=due_at-interval '2 days' WHERE id=reminder;
 SET LOCAL session_replication_role=replica;
 UPDATE catalog.store_items SET available=false WHERE id=998508;
 SET LOCAL session_replication_role=origin;
 r:=notifications.reconcile_basket_reminder(customer,reminder,items);
 IF r->>'state' IS DISTINCT FROM 'unavailable'
  OR jsonb_array_length(notifications.basket_reminder_history(customer,NULL)->'items')<>1
  OR notifications.set_basket_reminder(customer,gen_random_uuid(),true,items)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Withdrawn offer produced a receipt: %',r; END IF;
 -- History has a bounded, stable descending cursor even after many deliveries.
 SET LOCAL session_replication_role=replica;
 UPDATE catalog.store_items SET available=true WHERE id=998508;
 SET LOCAL session_replication_role=origin;
 FOR n IN 1..21 LOOP
  r:=notifications.set_basket_reminder(customer,gen_random_uuid(),true,items);
  reminder:=(r->>'id')::bigint;
  UPDATE notifications.basket_reminders SET created_at=created_at-interval '2 days',due_at=due_at-interval '2 days' WHERE id=reminder;
  r:=notifications.reconcile_basket_reminder(customer,reminder,items);
  IF r->>'state' IS DISTINCT FROM 'delivered' THEN RAISE EXCEPTION 'History setup failed'; END IF;
 END LOOP;
 r:=notifications.basket_reminder_history(customer,NULL);
 IF jsonb_array_length(r->'items')<>20 OR r->>'more' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'History first page failed: %',r; END IF;
 reminder:=(r->'items'->19->>'id')::bigint;
 r:=notifications.basket_reminder_history(customer,reminder);
 IF jsonb_array_length(r->'items')<>2 OR r->>'more' IS DISTINCT FROM 'false'
  OR (r->'items'->0->>'id')::bigint>=reminder THEN RAISE EXCEPTION 'History cursor failed: %',r; END IF;
END;
$test$;
ROLLBACK;
