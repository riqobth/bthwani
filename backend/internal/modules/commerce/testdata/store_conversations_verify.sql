-- Unified Store conversation inbox uses the owning order and inquiry journals.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (998201),(998202),(998203);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000998201',998201),
 ('00000000-0000-4000-8000-000000998202',998202),
 ('00000000-0000-4000-8000-000000998203',998203);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (998202,998202,'active'),(998203,998203,'active');
INSERT INTO merchants.stores(id,name) VALUES (998202,'Synthetic inbox Store'),(998203,'Other Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (998202,998202),(998203,998203);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at) VALUES
 (998202,'00000000-0000-4000-8000-000000998210','Synthetic inbox Store','City','Address','published',now()),
 (998203,'00000000-0000-4000-8000-000000998211','Other Store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id) VALUES (998202),(998203);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (998202,998202),(998203,998203);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 OVERRIDING SYSTEM VALUE VALUES
 (998220,'00000000-0000-4000-8000-000000998220',998201,998202,'pending','USD',100),
 (998221,'00000000-0000-4000-8000-000000998221',998201,998203,'pending','USD',100);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000998201';
 merchant uuid:='00000000-0000-4000-8000-000000998202';
 other_id uuid:='00000000-0000-4000-8000-000000998203';
 msg jsonb; page jsonb; older jsonb; inquiry bigint; order_msg bigint; inquiry_msg bigint; cursor_id bigint; n integer;
BEGIN
 msg:=commerce.send_order_message(customer,998220,NULL,gen_random_uuid(),'Order question');
 IF jsonb_typeof(msg) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Order send failed: %',msg; END IF;
 order_msg:=(msg->>'id')::bigint;
 msg:=commerce.send_inquiry(customer,998202,NULL,false,gen_random_uuid(),'Store question',NULL);
 IF jsonb_typeof(msg) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Inquiry send failed: %',msg; END IF;
 inquiry_msg:=(msg->>'id')::bigint;
 inquiry:=(commerce.inquiry_page(customer,998202,NULL,false,NULL)->>'inquiryId')::bigint;
 PERFORM commerce.send_order_message(customer,998221,NULL,gen_random_uuid(),'Other Store order');
 page:=commerce.store_conversations(merchant,998202,NULL);
 IF jsonb_array_length(page->'items')<>2
  OR page->'items'->0->>'kind' IS DISTINCT FROM 'inquiry'
  OR (page->'items'->0->>'id')::bigint IS DISTINCT FROM inquiry
  OR (page->'items'->0->>'latestId')::bigint IS DISTINCT FROM inquiry_msg
  OR page->'items'->0->>'unread' IS DISTINCT FROM 'true'
  OR page->'items'->1->>'kind' IS DISTINCT FROM 'order'
  OR (page->'items'->1->>'id')::bigint IS DISTINCT FROM 998220
  OR (page->'items'->1->>'latestId')::bigint IS DISTINCT FROM order_msg
  OR page->'items'->1->>'unread' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Unified inbox scope, order or unread incorrect: %',page;
 END IF;
 IF commerce.store_conversations(other_id,998202,NULL)<>'404'::jsonb OR
  commerce.store_conversations(merchant,998203,NULL)<>'404'::jsonb OR
  commerce.store_conversations(customer,998202,NULL)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Foreign inbox access accepted';
 END IF;
 IF commerce.mark_order_messages_read(merchant,998220,998202,order_msg)<>200 OR
  commerce.mark_inquiry_read(merchant,998202,inquiry,true,inquiry_msg)<>200 THEN
  RAISE EXCEPTION 'Read positions failed';
 END IF;
 page:=commerce.store_conversations(merchant,998202,NULL);
 IF EXISTS(SELECT FROM jsonb_array_elements(page->'items') e WHERE (e->>'unread')::boolean) THEN
  RAISE EXCEPTION 'Read conversations remain unread: %',page;
 END IF;
 -- A reply moves an older conversation to the top without clearing unread customer messages.
 msg:=commerce.send_order_message(customer,998220,NULL,gen_random_uuid(),'New order question');
 order_msg:=(msg->>'id')::bigint;
 PERFORM commerce.send_order_message(merchant,998220,998202,gen_random_uuid(),'Merchant response');
 page:=commerce.store_conversations(merchant,998202,NULL);
 IF page->'items'->0->>'kind' IS DISTINCT FROM 'order'
  OR (page->'items'->0->>'id')::bigint IS DISTINCT FROM 998220
  OR page->'items'->0->>'unread' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Renewed order or unread status missing: %',page;
 END IF;
 FOR n IN 1..52 LOOP
  SET LOCAL session_replication_role=replica;
  INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
   OVERRIDING SYSTEM VALUE VALUES(998300+n,gen_random_uuid(),998201,998202,'pending','USD',100);
  SET LOCAL session_replication_role=origin;
  msg:=commerce.send_order_message(customer,998300+n,NULL,gen_random_uuid(),'Page '||n);
  IF jsonb_typeof(msg) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Page seed failed: %',msg; END IF;
 END LOOP;
 page:=commerce.store_conversations(merchant,998202,NULL);
 cursor_id:=(page->'items'->49->>'latestId')::bigint;
 older:=commerce.store_conversations(merchant,998202,cursor_id);
 IF jsonb_array_length(page->'items')<>50 OR NOT (page->>'more')::boolean
  OR jsonb_array_length(older->'items')<>4 OR (older->>'more')::boolean
  OR EXISTS(SELECT FROM jsonb_array_elements(older->'items') e WHERE (e->>'latestId')::bigint>=cursor_id)
  OR NOT EXISTS(SELECT FROM jsonb_array_elements(older->'items') e WHERE e->>'kind'='inquiry') THEN
  RAISE EXCEPTION 'Unified inbox pagination failed: %, %',page,older;
 END IF;
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=998202 AND store_id=998202;
 IF commerce.store_conversations(merchant,998202,NULL)<>'404'::jsonb OR
  commerce.store_conversations(merchant,998202,cursor_id)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Revoked merchant retained inbox access';
 END IF;
END;
$test$;
ROLLBACK;
