BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(951001),(951002);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000951001',951001),('00000000-0000-4000-8000-000000951002',951002);
INSERT INTO operators.operators(id,person_id,state) VALUES(951001,951001,'active'),(951002,951002,'active');
INSERT INTO developer.grants(person_id,capability) VALUES
 (951001,'credentials_manage'),(951001,'webhooks_manage'),(951002,'credentials_manage');
INSERT INTO developer.scope_grants(person_id,capability,owner_scope) VALUES
 (951001,'credentials_manage','store:951001'),(951001,'webhooks_manage','store:951001'),
 (951002,'credentials_manage','store:951001');
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE actor uuid:='00000000-0000-4000-8000-000000951001';
 other uuid:='00000000-0000-4000-8000-000000951002';
 req uuid:='00000000-0000-4000-8000-000000951101';
 cancelled uuid:='00000000-0000-4000-8000-000000951102';
 hook uuid:='00000000-0000-4000-8000-000000951103';
 resource bigint; result jsonb;
BEGIN
 IF developer.resolve_management_request(actor,req,'credential',false)->>'state'<>'absent' THEN RAISE EXCEPTION 'Unexpected request'; END IF;
 resource:=developer.create_credential_request(actor,req,'store:951001','btw_95100101',repeat('a',64),ARRAY['orders:read'],NULL);
 result:=developer.resolve_management_request(actor,req,'credential',true);
 IF result->>'state'<>'created' OR (result->>'resourceId')::bigint<>resource THEN RAISE EXCEPTION 'Creation readback failed'; END IF;
 BEGIN
  PERFORM developer.create_credential_request(actor,req,'store:951001','btw_95100102',repeat('b',64),ARRAY['orders:read'],NULL);
  RAISE EXCEPTION 'Duplicate creation succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 BEGIN
  PERFORM developer.resolve_management_request(other,req,'credential',false);
  RAISE EXCEPTION 'Another operator read the request';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF developer.resolve_management_request(actor,cancelled,'credential',true)->>'state'<>'abandoned' THEN RAISE EXCEPTION 'Abandon failed'; END IF;
 BEGIN
  PERFORM developer.create_credential_request(actor,cancelled,'store:951001','btw_95100103',repeat('c',64),ARRAY['orders:read'],NULL);
  RAISE EXCEPTION 'Abandoned request created a credential';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 resource:=developer.create_webhook_request(actor,hook,'store:951001','https://example.invalid/hook',
  ARRAY['order.created'],repeat('a',64),'encrypted');
 IF (developer.resolve_management_request(actor,hook,'webhook',false)->>'resourceId')::bigint<>resource
 THEN RAISE EXCEPTION 'Webhook readback failed'; END IF;
 PERFORM developer.revoke_webhook_endpoint(actor,resource,1);
 IF developer.resolve_management_request(actor,hook,'webhook',false)->>'resourceState'<>'disabled'
 THEN RAISE EXCEPTION 'Revocation readback failed'; END IF;
END;
$test$;
ROLLBACK;
