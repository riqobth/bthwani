-- Run against a migrated disposable database. All synthetic changes roll back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (998101),(998102),(998103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000998101',998101),
 ('00000000-0000-4000-8000-000000998102',998102),
 ('00000000-0000-4000-8000-000000998103',998103);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (998102,998102,'active');
INSERT INTO merchants.stores(id,name) VALUES (998102,'Synthetic attachment Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (998102,998102);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
 VALUES (998102,'00000000-0000-4000-8000-000000998110','Synthetic attachment Store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id) VALUES (998102);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (998102,998102);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000998101';
 merchant uuid:='00000000-0000-4000-8000-000000998102';
 outsider uuid:='00000000-0000-4000-8000-000000998103';
 key1 uuid:='00000000-0000-4000-8000-000000998111';
 key2 uuid:='00000000-0000-4000-8000-000000998112';
 key3 uuid:='00000000-0000-4000-8000-000000998113';
 audio bytea:=decode('1a45dfa30000000000000000','hex');
 pdf bytea:=convert_to('%PDF-1.7 synthetic %%EOF','UTF8');
 result jsonb; doc jsonb; thread bigint; audio_id bigint; doc_id bigint;
BEGIN
 result:=commerce.send_inquiry_attachment(customer,998102,NULL,false,key1,'audio/webm',audio,NULL);
 IF result->>'audio' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Audio send failed: %',result; END IF;
 audio_id:=(result->>'id')::bigint;
 thread:=(commerce.inquiry_page(customer,998102,NULL,false,NULL)->>'inquiryId')::bigint;
 IF commerce.send_inquiry_attachment(customer,998102,NULL,false,key1,'audio/webm',audio,NULL)<>result OR
  commerce.send_inquiry_attachment(customer,998102,NULL,false,key1,'audio/webm',audio||decode('01','hex'),NULL)<>'409'::jsonb OR
  commerce.send_inquiry_attachment(customer,998102,NULL,false,key1,'application/pdf',pdf,NULL)<>'409'::jsonb OR
  commerce.send_inquiry(customer,998102,NULL,false,key1,'رسالة صوتية',NULL)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Audio replay collision failed'; END IF;
 doc:=commerce.send_inquiry_attachment(merchant,998102,thread,true,key2,'application/pdf',pdf,NULL);
 IF doc->>'document' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'PDF send failed: %',doc; END IF;
 doc_id:=(doc->>'id')::bigint;
 IF commerce.send_inquiry_attachment(merchant,998102,thread,true,key2,'application/pdf',pdf,NULL)<>doc OR
  commerce.send_inquiry_attachment(merchant,998102,thread,true,key2,'application/pdf',pdf||decode('0a','hex'),NULL)<>'409'::jsonb OR
  commerce.send_inquiry(merchant,998102,thread,true,key2,'مستند PDF',NULL)<>'409'::jsonb THEN
  RAISE EXCEPTION 'PDF replay collision failed'; END IF;
 PERFORM commerce.send_inquiry(customer,998102,NULL,false,key3,'رسالة صوتية',NULL);
 IF commerce.send_inquiry_attachment(customer,998102,NULL,false,key3,'audio/webm',audio,NULL)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Text to audio collision accepted'; END IF;
 IF commerce.read_inquiry_attachment(merchant,998102,thread,true,audio_id,'audio')->>'base64'
  IS DISTINCT FROM encode(audio,'base64') OR
  commerce.read_inquiry_attachment(customer,998102,NULL,false,doc_id,'document')->>'base64'
  IS DISTINCT FROM encode(pdf,'base64') THEN RAISE EXCEPTION 'Attachment readback failed'; END IF;
 IF commerce.read_inquiry_attachment(outsider,998102,NULL,false,audio_id,'audio')<>'404'::jsonb OR
  commerce.read_inquiry_attachment(outsider,998102,thread,true,doc_id,'document')<>'404'::jsonb OR
  commerce.read_inquiry_attachment(customer,998102,NULL,false,audio_id,'document')<>'404'::jsonb OR
  commerce.read_inquiry_attachment(customer,998103,NULL,false,audio_id,'audio')<>'404'::jsonb THEN
  RAISE EXCEPTION 'Unauthorized attachment read'; END IF;
 IF commerce.send_inquiry_attachment(customer,998102,NULL,false,key1,'audio/webm',decode('0000','hex'),NULL)<>'400'::jsonb OR
  commerce.send_inquiry_attachment(customer,998102,NULL,false,key1,'application/pdf',audio,NULL)<>'400'::jsonb OR
  commerce.send_inquiry_attachment(customer,998102,NULL,false,key1,'audio/ogg',audio,NULL)<>'400'::jsonb OR
  commerce.send_inquiry_attachment(customer,998102,NULL,false,key1,'audio/webm',audio||decode(repeat('00',1048576),'hex'),NULL)<>'400'::jsonb THEN
  RAISE EXCEPTION 'Invalid attachment accepted'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=998102 AND store_id=998102;
 IF commerce.read_inquiry_attachment(merchant,998102,thread,true,audio_id,'audio')<>'404'::jsonb OR
  commerce.send_inquiry_attachment(merchant,998102,thread,true,key2,'application/pdf',pdf,NULL)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Revoked grant retained attachment access'; END IF;
END;
$test$;
ROLLBACK;
