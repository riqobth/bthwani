-- +goose Up
-- Invitations can be issued before the recipient has an account.
CREATE TABLE identity.staff_claim_limits (
 person_id bigint PRIMARY KEY REFERENCES identity.people(id),
 window_started timestamptz NOT NULL, attempts integer NOT NULL CHECK(attempts>0)
);
ALTER TABLE identity.staff_invitations ALTER COLUMN person_id DROP NOT NULL;
ALTER TABLE identity.staff_invitations ADD COLUMN token_hash bytea UNIQUE
 CHECK (token_hash IS NULL OR octet_length(token_hash)=32);
-- Previous pending recipient-code invitations cannot be redeemed through the new protocol.
UPDATE identity.staff_invitations SET decision='revoked',revision=revision+1,decided_at=clock_timestamp()
 WHERE decision='pending' AND token_hash IS NULL;
ALTER TABLE identity.staff_invitations ADD CONSTRAINT staff_invitation_recipient_or_token
 CHECK (person_id IS NOT NULL OR token_hash IS NOT NULL);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.staff_request(subject uuid,operation text,target_store bigint,invitation uuid,body jsonb) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; owner_person bigint; generation bigint; i identity.staff_invitations%ROWTYPE;
 receipt identity.staff_receipts%ROWTYPE; policy jsonb; result jsonb; intent jsonb;
 key uuid; expected bigint; person bigint; role_name text; inv_seconds integer; access_seconds integer;
 now_at timestamptz; accepted boolean; new_version bigint; roles text[]; max_inv integer; max_access integer;
BEGIN
 IF operation IS NULL OR operation NOT IN ('publish','issue','revoke','preview','claim') OR body IS NULL
  THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN 'null'::jsonb; END IF;
 IF operation='publish' THEN
  IF identity.staff_policy_actor(subject) IS DISTINCT FROM actor THEN RETURN 'null'::jsonb; END IF;
 ELSIF operation NOT IN ('issue','revoke','preview','claim') THEN RETURN '400'::jsonb; END IF;
 -- A token hash is a bearer credential. Only its digest reaches SQL.
 IF operation IN ('preview','claim') THEN
  INSERT INTO identity.staff_claim_limits(person_id,window_started,attempts) VALUES(actor,clock_timestamp(),1)
  ON CONFLICT(person_id) DO UPDATE SET
   window_started=CASE WHEN identity.staff_claim_limits.window_started<=clock_timestamp()-interval '1 minute'
    THEN clock_timestamp() ELSE identity.staff_claim_limits.window_started END,
   attempts=CASE WHEN identity.staff_claim_limits.window_started<=clock_timestamp()-interval '1 minute'
    THEN 1 ELSE identity.staff_claim_limits.attempts+1 END
  WHERE identity.staff_claim_limits.window_started<=clock_timestamp()-interval '1 minute'
   OR identity.staff_claim_limits.attempts<30;
  IF NOT FOUND THEN RETURN '429'::jsonb; END IF;
  IF coalesce(body->>'tokenHash','') !~ '^[0-9a-f]{64}$' THEN RETURN '400'::jsonb; END IF;
  SELECT * INTO i FROM identity.staff_invitations WHERE token_hash=decode(body->>'tokenHash','hex');
  IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
  target_store:=i.store_id;
  invitation:=i.id;
 END IF;
 IF operation='preview' THEN
  generation:=identity.lock_staff_epoch(target_store);
  owner_person:=identity.current_staff_owner(target_store);
  now_at:=clock_timestamp();
  SELECT * INTO i FROM identity.staff_invitations WHERE id=invitation;
  IF NOT EXISTS(SELECT FROM identity.identity_links WHERE provider_subject=subject AND person_id=actor)
   OR i.decision<>'pending' OR i.owner_generation<>generation OR i.owner_id IS DISTINCT FROM owner_person
   OR i.invitation_expires_at<=now_at OR i.owner_id=actor THEN RETURN 'null'::jsonb; END IF;
  RETURN jsonb_build_object('id',i.id,'storeId',i.store_id,'storeName',(SELECT name FROM merchants.stores WHERE id=i.store_id),
   'role',i.role,'invitationExpiresAt',i.invitation_expires_at,'accessSeconds',i.access_seconds,'revision',i.revision);
 END IF;
 key:=(body->>'requestId')::uuid;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('identity.staff-request:'||key::text,0));
 -- Issuance retries generate a fresh secret in Go. It is never part of the receipt.
 intent:=jsonb_build_object('operation',operation,'store',target_store,'invitation',invitation,
  'body',CASE WHEN operation='issue' THEN body-'tokenHash' ELSE body END);
 IF operation='publish' THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('identity.staff-policy',0));
 ELSE

  generation:=identity.lock_staff_epoch(target_store);
  owner_person:=identity.current_staff_owner(target_store);
  IF generation IS NULL OR owner_person IS NULL OR (operation IN ('issue','revoke') AND owner_person<>actor)
   OR NOT EXISTS(SELECT FROM identity.identity_links WHERE provider_subject=subject AND person_id=actor)
   THEN RETURN 'null'::jsonb; END IF;
 END IF;
 SELECT * INTO receipt FROM identity.staff_receipts WHERE request_id=key;
 IF FOUND THEN
  IF receipt.actor_id<>actor OR receipt.intent IS DISTINCT FROM intent THEN RETURN '409'::jsonb; END IF;
  IF operation='issue' THEN RETURN jsonb_build_object('invitation',receipt.result,'issued',false); END IF;
  RETURN receipt.result;
 END IF;
 now_at:=clock_timestamp();
 IF operation='publish' THEN
  policy:=identity.staff_policy_json();
  expected:=(body->>'expectedVersion')::bigint;
  SELECT coalesce(array_agg(value ORDER BY value),'{}'::text[]) INTO roles FROM jsonb_array_elements_text(body->'roles');
  max_inv:=(body->>'maximumInvitationSeconds')::integer;
  max_access:=(body->>'maximumAccessSeconds')::integer;
  IF expected IS NULL OR expected<>(policy->>'version')::bigint THEN RETURN '409'::jsonb; END IF;
  IF roles IS NULL OR cardinality(roles)<>(SELECT count(DISTINCT x) FROM unnest(roles) x)
   OR NOT roles <@ ARRAY['manager','orders','catalog']::text[]
   OR (cardinality(roles)=0 AND (max_inv IS DISTINCT FROM 0 OR max_access IS DISTINCT FROM 0))
   OR (cardinality(roles)>0 AND (max_inv NOT BETWEEN 60 AND 2592000 OR max_access NOT BETWEEN 60 AND 31536000
    OR max_inv IS NULL OR max_access IS NULL)) THEN RETURN '400'::jsonb; END IF;
  new_version:=expected+1;
  INSERT INTO identity.staff_policies(version,request_id,actor_id,roles,maximum_invitation_seconds,maximum_access_seconds)
   VALUES(new_version,key,actor,roles,max_inv,max_access);
  result:=identity.staff_policy_json();
 ELSIF operation='issue' THEN
  PERFORM pg_advisory_xact_lock_shared(hashtextextended('identity.staff-policy',0));
  policy:=identity.staff_policy_json();
  IF coalesce(body->>'tokenHash','') !~ '^[0-9a-f]{64}$' THEN RETURN '400'::jsonb; END IF;
  role_name:=body->>'role';
  inv_seconds:=(body->>'invitationSeconds')::integer; access_seconds:=(body->>'accessSeconds')::integer;
  IF role_name IS NULL OR NOT (policy->'roles' ? role_name) OR inv_seconds IS NULL OR access_seconds IS NULL
   OR inv_seconds NOT BETWEEN 60 AND (policy->>'maximumInvitationSeconds')::integer
   OR access_seconds NOT BETWEEN 60 AND (policy->>'maximumAccessSeconds')::integer THEN RETURN '400'::jsonb; END IF;
  now_at:=clock_timestamp();
  INSERT INTO identity.staff_invitations(id,store_id,person_id,owner_id,owner_generation,role,policy_version,
   invitation_seconds,access_seconds,issued_at,invitation_expires_at,token_hash)
  VALUES(key,target_store,NULL,actor,generation,role_name,(policy->>'version')::bigint,inv_seconds,access_seconds,
   now_at,now_at+make_interval(secs=>inv_seconds),decode(body->>'tokenHash','hex')) RETURNING * INTO i;
  result:=identity.staff_invitation_json(i);
 ELSE
  SELECT * INTO i FROM identity.staff_invitations WHERE id=invitation AND store_id=target_store;
  IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
  IF operation='claim' AND (i.token_hash IS NULL OR i.token_hash<>decode(body->>'tokenHash','hex')
    OR i.owner_id=actor OR (i.person_id IS NOT NULL AND i.person_id<>actor)) THEN RETURN 'null'::jsonb; END IF;
  expected:=(body->>'expectedRevision')::bigint;
  IF expected IS NULL OR expected<>i.revision THEN RETURN '409'::jsonb; END IF;
  IF operation='claim' THEN
   accepted:=(body->>'accept')::boolean;
   IF accepted IS NULL OR i.decision<>'pending' OR i.owner_generation<>generation OR i.owner_id<>owner_person
    OR i.invitation_expires_at<=now_at THEN RETURN '409'::jsonb; END IF;
   IF EXISTS(SELECT FROM identity.staff_invitations x LEFT JOIN identity.staff_access a ON a.invitation_id=x.id
    WHERE x.store_id=target_store AND x.person_id=actor AND x.id<>i.id AND x.owner_generation=generation
     AND x.decision='accepted' AND a.revoked_at IS NULL AND a.expires_at>now_at) THEN RETURN '409'::jsonb; END IF;
   UPDATE identity.staff_invitations SET person_id=actor,decision=CASE WHEN accepted THEN 'accepted' ELSE 'declined' END,
    revision=revision+1,decided_at=now_at WHERE id=i.id RETURNING * INTO i;
   IF accepted THEN
    INSERT INTO identity.staff_access(invitation_id,accepted_at,expires_at)
    VALUES(i.id,now_at,now_at+make_interval(secs=>i.access_seconds));
   END IF;
  ELSE
   IF i.decision NOT IN ('pending','accepted') THEN RETURN '409'::jsonb; END IF;
   UPDATE identity.staff_invitations SET decision='revoked',revision=revision+1,decided_at=now_at
    WHERE id=i.id RETURNING * INTO i;
   UPDATE identity.staff_access SET revoked_at=now_at WHERE invitation_id=i.id AND revoked_at IS NULL;
  END IF;
  result:=identity.staff_invitation_json(i);
 END IF;
 INSERT INTO identity.staff_receipts VALUES(key,actor,intent,result);
 IF operation='issue' THEN RETURN jsonb_build_object('invitation',result,'issued',true); END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.staff_request(subject uuid,operation text,target_store bigint,invitation uuid,body jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.staff_request(subject uuid,operation text,target_store bigint,invitation uuid,body jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.staff_read(subject uuid,operation text,target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; owner_person bigint; generation bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN 'null'::jsonb; END IF;
 IF operation='operator-policy' THEN
  IF identity.staff_policy_actor(subject) IS DISTINCT FROM actor THEN RETURN 'null'::jsonb; END IF;
  RETURN identity.staff_policy_json();
 ELSIF operation IN ('owner-policy','owner-list') THEN
  generation:=identity.lock_staff_epoch(target_store);
  owner_person:=identity.current_staff_owner(target_store);
  IF generation IS NULL OR owner_person IS DISTINCT FROM actor THEN RETURN 'null'::jsonb; END IF;
  IF operation='owner-policy' THEN RETURN identity.staff_policy_json(); END IF;
  SELECT coalesce(jsonb_agg(identity.staff_invitation_json(i) ORDER BY i.issued_at DESC,i.id),'[]'::jsonb)
   INTO result FROM identity.staff_invitations i WHERE i.store_id=target_store;
 ELSIF operation='workspaces' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('storeId',x.store_id,'name',x.name,'access',x.access)
   ORDER BY x.store_id),'[]'::jsonb) INTO result FROM (
   SELECT s.id store_id,s.name,'owner'::text access FROM merchants.stores s
   WHERE identity.current_staff_owner(s.id)=actor
   UNION ALL
   SELECT DISTINCT ON(i.store_id) i.store_id,s.name,i.role FROM identity.staff_invitations i
   JOIN identity.staff_access a ON a.invitation_id=i.id AND a.revoked_at IS NULL AND a.expires_at>clock_timestamp()
   JOIN identity.staff_store_epochs e ON e.store_id=i.store_id AND e.generation=i.owner_generation
   JOIN merchants.stores s ON s.id=i.store_id
   WHERE i.person_id=actor AND i.decision='accepted' AND identity.current_staff_owner(i.store_id)=i.owner_id
    AND i.owner_id<>actor ORDER BY 1,3
  ) x;
 ELSE RETURN '400'::jsonb;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.staff_read(subject uuid,operation text,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.staff_read(subject uuid,operation text,target_store bigint) TO scope_runtime;

-- Identity changes still revoke bound access after retiring recipient codes.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.staff_epoch_identity_change() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE sid bigint; person bigint;
BEGIN
 IF TG_TABLE_NAME='store_access_grants' THEN
  IF TG_OP='DELETE' THEN sid:=OLD.store_id; person:=OLD.person_id;
  ELSE sid:=NEW.store_id; person:=NEW.person_id; END IF;
  IF EXISTS(SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
   WHERE o.store_id=sid AND m.person_id=person) THEN PERFORM identity.bump_staff_epoch(sid); END IF;
 ELSE
  IF TG_OP='DELETE' THEN person:=OLD.person_id; ELSE person:=NEW.person_id; END IF;
  FOR sid IN SELECT o.store_id FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
   WHERE m.person_id=person ORDER BY o.store_id
  LOOP PERFORM identity.bump_staff_epoch(sid); END LOOP;
  IF TG_OP IN ('DELETE','UPDATE') THEN
   FOR sid IN SELECT DISTINCT store_id FROM identity.staff_invitations WHERE person_id=OLD.person_id ORDER BY store_id
   LOOP
    PERFORM identity.lock_staff_epoch(sid);
    UPDATE identity.staff_invitations SET decision='revoked',revision=revision+1,decided_at=clock_timestamp()
     WHERE store_id=sid AND person_id=OLD.person_id AND decision IN ('pending','accepted');
    UPDATE identity.staff_access a SET revoked_at=clock_timestamp() FROM identity.staff_invitations i
     WHERE a.invitation_id=i.id AND i.store_id=sid AND i.person_id=OLD.person_id AND a.revoked_at IS NULL;
   END LOOP;
  END IF;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.staff_epoch_identity_change() FROM PUBLIC;

DROP TABLE identity.staff_recipient_codes;
