-- +goose Up
CREATE TABLE identity.staff_store_epochs (
 store_id bigint PRIMARY KEY REFERENCES merchants.stores(id),
 generation bigint NOT NULL DEFAULT 1 CHECK(generation>0)
);
INSERT INTO identity.staff_store_epochs(store_id) SELECT id FROM merchants.stores;
CREATE TABLE identity.staff_policies (
 version bigint PRIMARY KEY CHECK(version>0), request_id uuid NOT NULL UNIQUE,
 actor_id bigint NOT NULL REFERENCES identity.people(id), roles text[] NOT NULL,
 maximum_invitation_seconds integer NOT NULL, maximum_access_seconds integer NOT NULL,
 published_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE identity.staff_recipient_codes (
 person_id bigint PRIMARY KEY REFERENCES identity.people(id), code uuid NOT NULL UNIQUE DEFAULT gen_random_uuid()
);
CREATE TABLE identity.staff_invitations (
 id uuid PRIMARY KEY, store_id bigint NOT NULL REFERENCES merchants.stores(id),
 person_id bigint NOT NULL REFERENCES identity.people(id), owner_id bigint NOT NULL REFERENCES identity.people(id),
 owner_generation bigint NOT NULL, role text NOT NULL CHECK(role IN ('manager','orders','catalog')),
 policy_version bigint NOT NULL REFERENCES identity.staff_policies(version),
 invitation_seconds integer NOT NULL, access_seconds integer NOT NULL,
 issued_at timestamptz NOT NULL, invitation_expires_at timestamptz NOT NULL,
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0),
 decision text NOT NULL DEFAULT 'pending' CHECK(decision IN ('pending','accepted','declined','revoked')),
 decided_at timestamptz
);
CREATE INDEX staff_invitations_store ON identity.staff_invitations(store_id,issued_at DESC);
CREATE INDEX staff_invitations_person ON identity.staff_invitations(person_id,issued_at DESC);
CREATE TABLE identity.staff_access (
 invitation_id uuid PRIMARY KEY REFERENCES identity.staff_invitations(id),
 accepted_at timestamptz NOT NULL, expires_at timestamptz NOT NULL, revoked_at timestamptz
);
CREATE TABLE identity.staff_receipts (
 request_id uuid PRIMARY KEY, actor_id bigint NOT NULL REFERENCES identity.people(id),
 intent jsonb NOT NULL, result jsonb NOT NULL
);
UPDATE identity.store_staff_grants SET revoked_at=coalesce(revoked_at,clock_timestamp()),
 updated_at=clock_timestamp() WHERE revoked_at IS NULL;

-- +goose StatementBegin
CREATE FUNCTION identity.bump_staff_epoch(target_store bigint) RETURNS void
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 INSERT INTO identity.staff_store_epochs(store_id) VALUES(target_store)
 ON CONFLICT(store_id) DO UPDATE SET generation=identity.staff_store_epochs.generation+1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.bump_staff_epoch(target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.lock_staff_epoch(target_store bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result bigint;
BEGIN
 INSERT INTO identity.staff_store_epochs(store_id) SELECT id FROM merchants.stores WHERE id=target_store
 ON CONFLICT(store_id) DO NOTHING;
 SELECT generation INTO result FROM identity.staff_store_epochs WHERE store_id=target_store FOR UPDATE;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.lock_staff_epoch(target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.current_staff_owner(target_store bigint) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT m.person_id FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
 JOIN identity.identity_links l ON l.person_id=m.person_id WHERE o.store_id=target_store;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.current_staff_owner(target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.staff_policy_actor(subject uuid) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; actor bigint;
BEGIN
 SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
  WHERE l.provider_subject=subject FOR KEY SHARE OF p;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT o.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o
  ON o.person_id=l.person_id AND o.state='active'
  WHERE l.provider_subject=subject AND l.person_id=person FOR SHARE OF l,o;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.staff_policy_actor(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.staff_policy_json() RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT jsonb_build_object('version',version,'roles',to_jsonb(roles),
  'maximumInvitationSeconds',maximum_invitation_seconds,'maximumAccessSeconds',maximum_access_seconds)
  FROM identity.staff_policies ORDER BY version DESC LIMIT 1),
  '{"version":0,"roles":[],"maximumInvitationSeconds":0,"maximumAccessSeconds":0}'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.staff_policy_json() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.staff_invitation_json(i identity.staff_invitations) RETURNS jsonb
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',i.id,'storeId',i.store_id,'personId',i.person_id,'role',i.role,
  'status',CASE WHEN i.decision='pending' AND (e.generation<>i.owner_generation
    OR identity.current_staff_owner(i.store_id) IS DISTINCT FROM i.owner_id) THEN 'revoked'
   WHEN i.decision='pending' AND i.invitation_expires_at<=clock_timestamp() THEN 'expired'
   WHEN i.decision='accepted' AND (a.revoked_at IS NOT NULL OR e.generation<>i.owner_generation
    OR identity.current_staff_owner(i.store_id) IS DISTINCT FROM i.owner_id) THEN 'revoked'
   WHEN i.decision='accepted' AND a.expires_at<=clock_timestamp() THEN 'expired' ELSE i.decision END,
  'revision',i.revision,'issuedAt',i.issued_at,'invitationExpiresAt',i.invitation_expires_at,
  'accessSeconds',i.access_seconds,'accessExpiresAt',a.expires_at,'policyVersion',i.policy_version)
 FROM identity.staff_store_epochs e LEFT JOIN identity.staff_access a ON a.invitation_id=i.id WHERE e.store_id=i.store_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.staff_invitation_json(i identity.staff_invitations) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.authorized_store_staff(subject uuid,target_store bigint,required_role text) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE generation bigint; owner_person bigint; person bigint; checked_at timestamptz;
BEGIN
 generation:=identity.lock_staff_epoch(target_store);
 IF generation IS NULL THEN RETURN NULL; END IF;
 owner_person:=identity.current_staff_owner(target_store);
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 checked_at:=clock_timestamp();
 IF owner_person IS NULL OR person IS NULL OR required_role NOT IN ('manager','orders','catalog') THEN RETURN NULL; END IF;
 IF EXISTS(SELECT FROM identity.staff_invitations i JOIN identity.staff_access a ON a.invitation_id=i.id
  WHERE i.store_id=target_store AND i.person_id=person AND i.owner_id=owner_person
   AND i.owner_generation=generation AND i.decision='accepted' AND i.role=required_role
   AND a.revoked_at IS NULL AND a.expires_at>checked_at) THEN RETURN person; END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.authorized_store_staff(subject uuid,target_store bigint,required_role text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.staff_request(subject uuid,operation text,target_store bigint,invitation uuid,body jsonb) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; owner_person bigint; generation bigint; i identity.staff_invitations%ROWTYPE;
 receipt identity.staff_receipts%ROWTYPE; policy jsonb; result jsonb; intent jsonb;
 key uuid; expected bigint; person bigint; role_name text; inv_seconds integer; access_seconds integer;
 now_at timestamptz; accepted boolean; new_version bigint; roles text[]; max_inv integer; max_access integer;
BEGIN
 IF operation IS NULL OR operation NOT IN ('publish','issue','revoke','decide') OR body IS NULL
  THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN 'null'::jsonb; END IF;
 IF operation='publish' THEN
  IF identity.staff_policy_actor(subject) IS DISTINCT FROM actor THEN RETURN 'null'::jsonb; END IF;
 ELSIF operation NOT IN ('issue','revoke','decide') THEN RETURN '400'::jsonb; END IF;
 key:=(body->>'requestId')::uuid;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('identity.staff-request:'||key::text,0));
 intent:=jsonb_build_object('operation',operation,'store',target_store,'invitation',invitation,'body',body);
 IF operation='publish' THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('identity.staff-policy',0));
 ELSE
  IF operation='decide' THEN
   SELECT * INTO i FROM identity.staff_invitations WHERE id=invitation AND person_id=actor;
   IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
   target_store:=i.store_id;
  END IF;
  generation:=identity.lock_staff_epoch(target_store);
  owner_person:=identity.current_staff_owner(target_store);
  IF generation IS NULL OR owner_person IS NULL OR (operation IN ('issue','revoke') AND owner_person<>actor)
   OR NOT EXISTS(SELECT FROM identity.identity_links WHERE provider_subject=subject AND person_id=actor)
   THEN RETURN 'null'::jsonb; END IF;
 END IF;
 SELECT * INTO receipt FROM identity.staff_receipts WHERE request_id=key;
 IF FOUND THEN
  IF receipt.actor_id<>actor OR receipt.intent IS DISTINCT FROM intent THEN RETURN '409'::jsonb; END IF;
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
  SELECT person_id INTO person FROM identity.staff_recipient_codes WHERE code=(body->>'recipientCode')::uuid;
  role_name:=body->>'role';
  inv_seconds:=(body->>'invitationSeconds')::integer; access_seconds:=(body->>'accessSeconds')::integer;
  IF person IS NULL OR person=actor OR NOT EXISTS(SELECT FROM identity.people WHERE id=person)
   OR role_name IS NULL OR NOT (policy->'roles' ? role_name) OR inv_seconds IS NULL OR access_seconds IS NULL
   OR inv_seconds NOT BETWEEN 60 AND (policy->>'maximumInvitationSeconds')::integer
   OR access_seconds NOT BETWEEN 60 AND (policy->>'maximumAccessSeconds')::integer THEN RETURN '400'::jsonb; END IF;
  now_at:=clock_timestamp();
  IF EXISTS(SELECT FROM identity.staff_invitations x LEFT JOIN identity.staff_access a ON a.invitation_id=x.id
   WHERE x.store_id=target_store AND x.person_id=person AND x.owner_generation=generation
    AND ((x.decision='pending' AND x.invitation_expires_at>now_at)
     OR (x.decision='accepted' AND a.revoked_at IS NULL AND a.expires_at>now_at))) THEN RETURN '409'::jsonb; END IF;
  INSERT INTO identity.staff_invitations(id,store_id,person_id,owner_id,owner_generation,role,policy_version,
   invitation_seconds,access_seconds,issued_at,invitation_expires_at)
  VALUES(key,target_store,person,actor,generation,role_name,(policy->>'version')::bigint,inv_seconds,access_seconds,
   now_at,now_at+make_interval(secs=>inv_seconds)) RETURNING * INTO i;
  result:=identity.staff_invitation_json(i);
 ELSE
  SELECT * INTO i FROM identity.staff_invitations WHERE id=invitation AND store_id=target_store;
  IF NOT FOUND OR (operation='decide' AND i.person_id<>actor) THEN RETURN 'null'::jsonb; END IF;
  expected:=(body->>'expectedRevision')::bigint;
  IF expected IS NULL OR expected<>i.revision THEN RETURN '409'::jsonb; END IF;
  IF operation='decide' THEN
   accepted:=(body->>'accept')::boolean;
   IF accepted IS NULL OR i.decision<>'pending' OR i.owner_generation<>generation OR i.owner_id<>owner_person
    OR i.invitation_expires_at<=now_at THEN RETURN '409'::jsonb; END IF;
   UPDATE identity.staff_invitations SET decision=CASE WHEN accepted THEN 'accepted' ELSE 'declined' END,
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
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.staff_request(subject uuid,operation text,target_store bigint,invitation uuid,body jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.staff_request(subject uuid,operation text,target_store bigint,invitation uuid,body jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.staff_read(subject uuid,operation text,target_store bigint) RETURNS jsonb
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
 ELSIF operation='my-list' THEN
  SELECT coalesce(jsonb_agg(identity.staff_invitation_json(i) ORDER BY i.issued_at DESC,i.id),'[]'::jsonb)
   INTO result FROM identity.staff_invitations i WHERE i.person_id=actor;
 ELSIF operation='code' THEN
  INSERT INTO identity.staff_recipient_codes(person_id) VALUES(actor) ON CONFLICT(person_id) DO NOTHING;
  SELECT jsonb_build_object('code',code) INTO result FROM identity.staff_recipient_codes WHERE person_id=actor;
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

DROP FUNCTION identity.grant_store_staff(uuid,bigint,bigint,text,bigint);
DROP FUNCTION identity.list_store_staff(uuid,bigint);
DROP FUNCTION identity.revoke_store_staff(uuid,bigint,bigint,bigint);
