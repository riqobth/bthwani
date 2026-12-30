BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(931001),(931002);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000931001',931001),
 ('00000000-0000-4000-8000-000000931002',931002);
INSERT INTO operators.operators(id,person_id,state) VALUES(931001,931001,'active'),(931002,931002,'active');
INSERT INTO developer.grants(person_id,capability) VALUES(931001,'credentials_manage'),(931002,'credentials_manage');
INSERT INTO developer.scope_grants(person_id,capability,owner_scope) VALUES
 (931001,'credentials_manage','store:931001'),(931002,'credentials_manage','store:931002');
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000931001';
 other uuid:='00000000-0000-4000-8000-000000931002'; target_id bigint; expired bigint; replacement jsonb;
BEGIN
 target_id:=developer.create_credential(actor,'store:931001','btw_93100101',repeat('a',64),ARRAY['orders:read'],clock_timestamp()+interval '1 hour');
 expired:=developer.create_credential(actor,'store:931001','btw_93100102',repeat('b',64),ARRAY['orders:read'],clock_timestamp()+interval '1 hour');
 UPDATE developer.api_credentials SET expires_at=clock_timestamp()-interval '1 second' WHERE api_credentials.id=expired;
 BEGIN
  PERFORM developer.rotate_credential(other,target_id,1,'btw_93100103',repeat('c',64));
  RAISE EXCEPTION 'Cross-scope rotation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM developer.rotate_credential(actor,expired,1,'btw_93100104',repeat('d',64));
  RAISE EXCEPTION 'Expired rotation succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 replacement:=developer.rotate_credential(actor,target_id,1,'btw_93100105',repeat('e',64));
 IF NOT EXISTS(SELECT FROM developer.management_events WHERE actor_person_id=931001
   AND owner_scope='store:931001' AND action='credential.rotated' AND resource_id=target_id AND revision=2)
 THEN RAISE EXCEPTION 'Rotation audit missing'; END IF;
 BEGIN
  DELETE FROM developer.management_events WHERE resource_id=target_id;
  RAISE EXCEPTION 'Audit deletion succeeded';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 IF replacement->>'ownerScope'<>'store:931001' OR replacement->'scopes'<>'["orders:read"]'::jsonb
  OR NOT EXISTS(SELECT FROM developer.api_credentials WHERE api_credentials.id=target_id AND state='rotated' AND revision=2)
  OR NOT EXISTS(SELECT FROM developer.api_credentials WHERE api_credentials.id=(replacement->>'id')::bigint
    AND state='active' AND expires_at=(SELECT expires_at FROM developer.api_credentials WHERE api_credentials.id=target_id))
 THEN RAISE EXCEPTION 'Rotation did not preserve authority and expiry'; END IF;
 BEGIN
  PERFORM developer.rotate_credential(actor,target_id,1,'btw_93100106',repeat('f',64));
  RAISE EXCEPTION 'Stale rotation succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
END;
$test$;
ROLLBACK;
