BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id)
 VALUES (902002,902002),(902002,902004),(902002,902005),(902003,902006);
INSERT INTO merchants.merchants(id,person_id,state) VALUES(902003,902003,'active');
INSERT INTO merchants.stores(id,name) VALUES (902004,'Second Store'),(902005,'Third Store'),(902006,'Other business');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (902004,902002),(902005,902002),(902006,902003);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at,marketplace_consent)
 VALUES (902004,gen_random_uuid(),'Second Store','City','Address','published',now(),true),
 (902005,gen_random_uuid(),'Third Store','City','Address','published',now(),true),
 (902006,gen_random_uuid(),'Other business','City','Address','published',now(),true);
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES
 (902004,true,false),(902005,true,false),(902006,true,false);
UPDATE merchants.store_drafts SET marketplace_consent=true WHERE store_id=902002;
SET LOCAL session_replication_role=origin;
DO $$
DECLARE
 owner_subject uuid:='00000000-0000-4000-8000-000000902002';
 outsider uuid:='00000000-0000-4000-8000-000000902003';
 request_key uuid:=gen_random_uuid(); result bigint; data jsonb;
BEGIN
 IF merchants.change_store_business_link(outsider,902002,902004,'link',0,gen_random_uuid())<>-4 OR
  merchants.change_store_business_link(owner_subject,902002,902006,'link',0,gen_random_uuid())<>-4 THEN
  RAISE EXCEPTION 'Unauthorized cross-business link'; END IF;
 IF merchants.store_business_links(outsider,902002,0)<>'403'::jsonb THEN
  RAISE EXCEPTION 'Unauthorized private read'; END IF;
 result:=merchants.change_store_business_link(owner_subject,902002,902004,'link',0,request_key);
 IF result<>1 OR merchants.change_store_business_link(owner_subject,902002,902004,'link',0,request_key)<>1 OR
  merchants.change_store_business_link(owner_subject,902002,902005,'link',0,request_key)<>-1 OR
  merchants.change_store_business_link(owner_subject,902002,902005,'link',0,gen_random_uuid())<>-1 THEN
  RAISE EXCEPTION 'Replay or revision fencing failed'; END IF;
 data:=merchants.store_business_links(owner_subject,902002,0);
 IF data->'linked'<>'true'::jsonb OR jsonb_array_length(data->'members')<>1 OR
  (data->'members'->0->>'id')::bigint<>902004 OR data->>'revision'<>'1' THEN
  RAISE EXCEPTION 'Owner read failed: %',data; END IF;
 result:=merchants.change_store_business_link(owner_subject,902002,902005,'link',1,gen_random_uuid());
 IF result<>2 THEN RAISE EXCEPTION 'Group extension failed: %',result; END IF;
 data:=merchants.related_public_stores(902002);
 IF jsonb_array_length(data)<>3 THEN RAISE EXCEPTION 'Public group read failed: %',data; END IF;
 -- A withdrawn anchor may not disclose any relationships.
 UPDATE merchants.store_drafts SET marketplace_consent=false WHERE store_id=902002;
 IF merchants.related_public_stores(902002)<>'[]'::jsonb OR
  jsonb_array_length(merchants.related_public_stores(902004))<>2 THEN
  RAISE EXCEPTION 'Withdrawn Store leaked through public relationships'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp()
  WHERE person_id=902002 AND store_id=902004;
 IF merchants.change_store_business_link(owner_subject,902004,NULL,'unlink',2,gen_random_uuid())<>-4 THEN
  RAISE EXCEPTION 'Revoked grant could unlink'; END IF;
 data:=merchants.store_business_links(owner_subject,902002,0);
 IF EXISTS(SELECT FROM jsonb_array_elements(data->'members') x WHERE (x->>'id')::bigint=902004) THEN
  RAISE EXCEPTION 'Revoked peer was disclosed'; END IF;
 -- An authorized owner can unlink their unpublished Store without modifying peers.
 result:=merchants.change_store_business_link(owner_subject,902002,NULL,'unlink',2,gen_random_uuid());
 IF result<>3 OR jsonb_array_length(merchants.related_public_stores(902005))<>2 OR
  merchants.related_public_stores(902002)<>'[]'::jsonb THEN
  RAISE EXCEPTION 'Unlink did not preserve other members'; END IF;
END $$;
ROLLBACK;
