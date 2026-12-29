-- Isolated synthetic participants; exercise the same owner functions used by HTTP.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (998001),(998002),(998003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000998001',998001),
 ('00000000-0000-4000-8000-000000998002',998002),
 ('00000000-0000-4000-8000-000000998003',998003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (998002,998002,'active');
INSERT INTO merchants.stores(id,name) VALUES (998002,'Synthetic inquiry Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (998002,998002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
 VALUES (998002,'00000000-0000-4000-8000-000000998010','Synthetic inquiry Store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id) VALUES (998002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (998002,998002);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000998001';
 merchant uuid:='00000000-0000-4000-8000-000000998002';
 other_id uuid:='00000000-0000-4000-8000-000000998003';
 request_key uuid:='00000000-0000-4000-8000-000000998011';
 first_message jsonb; reply jsonb; page jsonb; thread bigint; first_id bigint; reply_id bigint;
BEGIN
 IF commerce.inquiry_page(customer,998002,NULL,false,NULL)->'items'<>'[]'::jsonb THEN
  RAISE EXCEPTION 'Empty inquiry read failed'; END IF;
 first_message:=commerce.send_inquiry(customer,998002,NULL,false,request_key,'Hello',NULL);
 IF jsonb_typeof(first_message)<>'object' THEN RAISE EXCEPTION 'Send failed: %',first_message; END IF;
 first_id:=(first_message->>'id')::bigint;
 page:=commerce.inquiry_page(customer,998002,NULL,false,NULL);
 thread:=(page->>'inquiryId')::bigint;
 IF thread IS NULL OR page->'items'->0<>first_message OR
  commerce.send_inquiry(customer,998002,NULL,false,request_key,'Hello',NULL)<>first_message OR
  commerce.send_inquiry(customer,998002,NULL,false,request_key,'Changed',NULL)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Inquiry replay failed'; END IF;
 IF commerce.inquiry_inbox(other_id,998002,NULL)<>'404'::jsonb OR
  commerce.inquiry_page(other_id,998002,thread,true,NULL)<>'404'::jsonb OR
  commerce.send_inquiry(other_id,998002,thread,true,request_key,'No',NULL)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Foreign merchant access'; END IF;
 IF commerce.inquiry_inbox(merchant,998002,NULL)->'items'->0->>'unread' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Inbox unread missing'; END IF;
 reply:=commerce.send_inquiry(merchant,998002,thread,true,'00000000-0000-4000-8000-000000998012','Reply',NULL);
 IF jsonb_typeof(reply)<>'object' THEN RAISE EXCEPTION 'Reply failed: %',reply; END IF;
 reply_id:=(reply->>'id')::bigint;
 IF commerce.inquiry_inbox(merchant,998002,NULL)->'items'->0->>'unread' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Merchant reply incorrectly cleared unread customer message'; END IF;
 IF commerce.mark_inquiry_read(customer,998002,NULL,false,first_id)<>200 THEN
  RAISE EXCEPTION 'First read position failed'; END IF;
 IF commerce.mark_inquiry_read(customer,998002,NULL,false,reply_id)<>200 THEN
  RAISE EXCEPTION 'Reply read position failed'; END IF;
 IF commerce.mark_inquiry_read(customer,998002,NULL,false,first_id)<>200 OR
  NOT EXISTS(SELECT FROM commerce.inquiry_reads WHERE inquiry_id=thread AND reader_id=998001 AND through_id=reply_id) THEN
  RAISE EXCEPTION 'Read position failed'; END IF;
 -- Inbox order follows the most recent message, including a renewed older thread.
 PERFORM commerce.send_inquiry(other_id,998002,NULL,false,'00000000-0000-4000-8000-000000998013','Other',NULL);
 reply:=commerce.send_inquiry(customer,998002,NULL,false,'00000000-0000-4000-8000-000000998014','Follow up',NULL);
 page:=commerce.inquiry_inbox(merchant,998002,NULL);
 IF (page->'items'->0->>'id')::bigint<>thread OR
  (page->'items'->0->>'latestId')::bigint<>(reply->>'id')::bigint OR
  jsonb_array_length(commerce.inquiry_inbox(merchant,998002,(reply->>'id')::bigint)->'items')<>1 THEN
  RAISE EXCEPTION 'Inbox activity ordering or cursor failed: %',page; END IF;
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=998002 AND store_id=998002;
 IF commerce.inquiry_inbox(merchant,998002,NULL)<>'404'::jsonb OR
  commerce.inquiry_page(merchant,998002,thread,true,NULL)<>'404'::jsonb OR
  commerce.mark_inquiry_read(merchant,998002,thread,true,first_id)<>404 OR
  commerce.send_inquiry(merchant,998002,thread,true,request_key,'No',NULL)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Revoked grant retained access'; END IF;
END;
$test$;
ROLLBACK;
