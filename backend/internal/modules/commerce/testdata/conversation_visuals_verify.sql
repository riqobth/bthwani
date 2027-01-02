-- Synthetic signature fixtures exercise database scope and replay. Full media
-- decoding and metadata removal are verified by the application media tests.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (998401),(998402),(998403);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000998401',998401),
 ('00000000-0000-4000-8000-000000998402',998402),
 ('00000000-0000-4000-8000-000000998403',998403);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (998402,998402,'active');
INSERT INTO merchants.stores(id,name) VALUES (998402,'Synthetic visual Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (998402,998402);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
 VALUES (998402,'00000000-0000-4000-8000-000000998410','Synthetic visual Store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id) VALUES (998402);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (998402,998402);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 OVERRIDING SYSTEM VALUE VALUES (998420,'00000000-0000-4000-8000-000000998420',998401,998402,'pending','USD',100);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000998401';
 merchant uuid:='00000000-0000-4000-8000-000000998402';
 outsider uuid:='00000000-0000-4000-8000-000000998403';
 image bytea:=decode('ffd8ff00000000000000ffd9','hex');
 alternate_image bytea:=decode('ffd8ff01000000000000ffd9','hex');
 png bytea:=decode('89504e470d0a1a0a0000000049454e44ae426082','hex');
 alternate_png bytea:=decode('89504e470d0a1a0a010000000049454e44ae426082','hex');
 video bytea:=decode('000000186674797069736f6d0000000069736f6d6d703432000000086d6f6f76000000086d646174','hex');
 key1 uuid:=gen_random_uuid(); key2 uuid:=gen_random_uuid(); key3 uuid:=gen_random_uuid(); key4 uuid:=gen_random_uuid();
 a jsonb; b jsonb; c jsonb; d jsonb; thread bigint; image_id bigint; video_id bigint; order_image_id bigint; order_video_id bigint;
BEGIN
 a:=commerce.send_inquiry_visual(customer,998402,NULL,false,key1,'image/jpeg',image,sha256(image),NULL);
 IF a->>'image' IS DISTINCT FROM 'true' OR a ? 'video' THEN RAISE EXCEPTION 'Inquiry image failed: %',a; END IF;
 image_id:=(a->>'id')::bigint;
 thread:=(commerce.inquiry_page(customer,998402,NULL,false,NULL)->>'inquiryId')::bigint;
 b:=commerce.send_inquiry_visual(merchant,998402,thread,true,key2,'video/mp4',video,sha256(video),NULL);
 IF b->>'video' IS DISTINCT FROM 'true' OR b ? 'image' THEN RAISE EXCEPTION 'Inquiry video failed: %',b; END IF;
 video_id:=(b->>'id')::bigint;
 c:=commerce.send_order_visual(customer,998420,NULL,key3,'image/png',png,sha256(png));
 d:=commerce.send_order_visual(merchant,998420,998402,key4,'video/mp4',video,sha256(video));
 IF c->>'image' IS DISTINCT FROM 'true' OR d->>'video' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Order visuals failed: %, %',c,d; END IF;
 order_image_id:=(c->>'id')::bigint; order_video_id:=(d->>'id')::bigint;
 IF commerce.send_inquiry_visual(customer,998402,NULL,false,key1,'image/jpeg',image,sha256(image),NULL)<>a
  OR commerce.send_inquiry_visual(merchant,998402,thread,true,key2,'video/mp4',video,sha256(video),NULL)<>b
  OR commerce.send_order_visual(customer,998420,NULL,key3,'image/png',png,sha256(png))<>c
  OR commerce.send_order_visual(merchant,998420,998402,key4,'video/mp4',video,sha256(video))<>d THEN
  RAISE EXCEPTION 'Visual replay failed'; END IF;
 -- The same original may be encoded differently by qualified hosts. Replay
 -- returns the first stored encoding, while a changed original conflicts.
 IF commerce.send_inquiry_visual(customer,998402,NULL,false,key1,'image/jpeg',alternate_image,sha256(image),NULL)<>a
  OR commerce.send_order_visual(customer,998420,NULL,key3,'image/png',alternate_png,sha256(png))<>c
  OR commerce.send_order_visual(customer,998420,NULL,key3,'image/png',png,sha256(image))<>'409'::jsonb
  OR commerce.send_inquiry_visual(customer,998402,NULL,false,key1,'image/jpeg',image,sha256(png),NULL)<>'409'::jsonb
  OR commerce.send_order_visual(customer,998420,NULL,key3,'image/png',png,NULL)<>'400'::jsonb
  OR commerce.send_inquiry_visual(customer,998402,NULL,false,key1,'image/jpeg',image,decode('00','hex'),NULL)<>'400'::jsonb
 THEN RAISE EXCEPTION 'Original digest replay or validation failed'; END IF;
 IF commerce.send_inquiry_visual(customer,998402,NULL,false,key1,'image/jpeg',image||decode('00','hex'),sha256(image||decode('00','hex')),NULL)<>'400'::jsonb
  OR commerce.send_inquiry_visual(customer,998402,NULL,false,key1,'image/png',png,sha256(png),NULL)<>'409'::jsonb
  OR commerce.send_inquiry(customer,998402,NULL,false,key1,'صورة',NULL)<>'409'::jsonb
  OR commerce.send_inquiry_attachment(customer,998402,NULL,false,key1,'audio/webm',decode('1a45dfa30000000000000000','hex'),NULL)<>'409'::jsonb
  OR commerce.send_order_visual(customer,998420,NULL,key3,'video/mp4',video,sha256(video))<>'409'::jsonb
  OR commerce.send_order_message(customer,998420,NULL,key3,'صورة')<>'409'::jsonb
  OR commerce.send_order_document(customer,998420,NULL,key3,convert_to('%PDF-1.7 synthetic %%EOF','UTF8'))<>'409'::jsonb THEN
  RAISE EXCEPTION 'Cross-media identity conflict failed'; END IF;
 IF commerce.read_inquiry_visual(merchant,998402,thread,true,image_id,'image')->>'base64' IS DISTINCT FROM encode(image,'base64')
  OR commerce.read_inquiry_visual(customer,998402,NULL,false,video_id,'video')->>'base64' IS DISTINCT FROM encode(video,'base64')
  OR commerce.read_order_visual(customer,998420,NULL,order_video_id,'video')->>'base64' IS DISTINCT FROM encode(video,'base64')
  OR commerce.read_order_visual(merchant,998420,998402,order_image_id,'image')->>'base64' IS DISTINCT FROM encode(png,'base64') THEN
  RAISE EXCEPTION 'Visual readback failed'; END IF;
 IF commerce.read_inquiry_visual(outsider,998402,NULL,false,image_id,'image')<>'404'::jsonb
  OR commerce.read_inquiry_visual(customer,998402,NULL,false,video_id,'image')<>'404'::jsonb
  OR commerce.read_order_visual(outsider,998420,NULL,order_image_id,'image')<>'404'::jsonb
  OR commerce.read_order_visual(customer,998420,NULL,image_id,'image')<>'404'::jsonb
  OR commerce.send_order_visual(outsider,998420,NULL,gen_random_uuid(),'image/jpeg',image,sha256(image))<>'404'::jsonb
  OR commerce.send_inquiry_visual(outsider,998402,thread,true,gen_random_uuid(),'image/jpeg',image,sha256(image),NULL)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Unauthorized visual access'; END IF;
 IF commerce.send_order_visual(customer,998420,NULL,gen_random_uuid(),'image/jpeg',png,sha256(png))<>'400'::jsonb
  OR commerce.send_inquiry_visual(customer,998402,NULL,false,gen_random_uuid(),'video/mp4',image,sha256(image),NULL)<>'400'::jsonb
  OR commerce.send_order_visual(customer,998420,NULL,gen_random_uuid(),'image/jpeg',image||decode(repeat('00',5242880),'hex'),sha256(image||decode(repeat('00',5242880),'hex')))<>'400'::jsonb
  OR commerce.send_order_visual(customer,998420,NULL,gen_random_uuid(),'image/svg+xml',image,sha256(image))<>'400'::jsonb THEN
  RAISE EXCEPTION 'Invalid visual accepted'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=998402 AND store_id=998402;
 IF commerce.read_inquiry_visual(merchant,998402,thread,true,image_id,'image')<>'404'::jsonb
  OR commerce.read_order_visual(merchant,998420,998402,order_image_id,'image')<>'404'::jsonb
  OR commerce.send_inquiry_visual(merchant,998402,thread,true,key2,'video/mp4',video,sha256(video),NULL)<>'404'::jsonb
  OR commerce.send_order_visual(merchant,998420,998402,key4,'video/mp4',video,sha256(video))<>'404'::jsonb THEN
  RAISE EXCEPTION 'Revoked visual access'; END IF;
END;
$test$;
ROLLBACK;
