-- Isolated participants exercise notification metadata without exposing message bodies.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (998101),(998102),(998103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000998101',998101),
 ('00000000-0000-4000-8000-000000998102',998102),
 ('00000000-0000-4000-8000-000000998103',998103);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (998102,998102,'active');
INSERT INTO merchants.stores(id,name) VALUES (998102,'Synthetic notification Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (998102,998102);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
 VALUES (998102,'00000000-0000-4000-8000-000000998110','Synthetic notification Store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id) VALUES (998102);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (998102,998102);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000998101';
 merchant uuid:='00000000-0000-4000-8000-000000998102';
 other_id uuid:='00000000-0000-4000-8000-000000998103';
 message jsonb; page jsonb; older jsonb; thread bigint; first_id bigint; reply_id bigint; cursor_id bigint;
BEGIN
 message:=commerce.send_inquiry(customer,998102,NULL,false,gen_random_uuid(),'Private question',NULL);
 IF jsonb_typeof(message) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Initial inquiry failed: %',message; END IF;
 first_id:=(message->>'id')::bigint;
 thread:=(commerce.inquiry_page(customer,998102,NULL,false,NULL)->>'inquiryId')::bigint;
 message:=commerce.send_inquiry(merchant,998102,thread,true,gen_random_uuid(),'Private reply',NULL);
 reply_id:=(message->>'id')::bigint;
 page:=notifications.inquiry_history(merchant,998102,NULL);
 IF jsonb_array_length(page->'items')<>1 OR (page->'items'->0->>'id')::bigint<>first_id
  OR (page->'items'->0->>'read')::boolean OR (page->'items'->0 ? 'body')
  OR (page->'items'->0->>'inquiryId')::bigint<>thread
  OR (page->'items'->0->>'storeId')::bigint<>998102 THEN
  RAISE EXCEPTION 'Merchant notification metadata incorrect: %',page;
 END IF;
 page:=notifications.inquiry_history(customer,NULL,NULL);
 IF jsonb_array_length(page->'items')<>1 OR (page->'items'->0->>'id')::bigint<>reply_id
  OR (page->'items'->0 ? 'body') THEN RAISE EXCEPTION 'Customer notification metadata incorrect: %',page; END IF;
 IF commerce.mark_inquiry_read(customer,998102,NULL,false,reply_id)<>200 OR
  NOT (notifications.inquiry_history(customer,NULL,NULL)->'items'->0->>'read')::boolean THEN
  RAISE EXCEPTION 'Customer read state missing'; END IF;
 IF commerce.mark_inquiry_read(merchant,998102,thread,true,first_id)<>200 OR
  NOT (notifications.inquiry_history(merchant,998102,NULL)->'items'->0->>'read')::boolean THEN
  RAISE EXCEPTION 'Merchant read state missing'; END IF;
 IF notifications.inquiry_history(other_id,NULL,NULL)->'items'<>'[]'::jsonb OR
  notifications.inquiry_history(other_id,998102,NULL)<>'404'::jsonb OR
  notifications.inquiry_history(merchant,0,NULL)<>'400'::jsonb THEN
  RAISE EXCEPTION 'Foreign or invalid scope accepted'; END IF;
 FOR n IN 1..21 LOOP
  message:=commerce.send_inquiry(customer,998102,NULL,false,gen_random_uuid(),'More',NULL);
  IF jsonb_typeof(message) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Send failed: %',message; END IF;
 END LOOP;
 page:=notifications.inquiry_history(merchant,998102,NULL);
 cursor_id:=(page->'items'->19->>'id')::bigint;
 older:=notifications.inquiry_history(merchant,998102,cursor_id);
 IF jsonb_array_length(page->'items')<>20 OR NOT (page->>'more')::boolean
  OR jsonb_array_length(older->'items')<>2 OR (older->'items'->0->>'id')::bigint>=cursor_id THEN
  RAISE EXCEPTION 'Notification pagination failed: %, %',page,older; END IF;
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=998102 AND store_id=998102;
 IF notifications.inquiry_history(merchant,998102,NULL)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Revoked merchant retained notification access'; END IF;
END;
$test$;
ROLLBACK;
