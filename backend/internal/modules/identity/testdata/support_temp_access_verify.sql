-- Temporary read-only support access grants verification (#53, #59).
BEGIN;
INSERT INTO identity.people(id) VALUES (909001),(909002),(909003),(909004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000909001',909001),
 ('00000000-0000-4000-8000-000000909002',909002),
 ('00000000-0000-4000-8000-000000909003',909003),
 ('00000000-0000-4000-8000-000000909004',909004);
INSERT INTO operators.operators(id,person_id,state) VALUES (909001,909001,'active');

DO $test$
DECLARE
 op_subject uuid := '00000000-0000-4000-8000-000000909001';
 support_subject uuid := '00000000-0000-4000-8000-000000909002';
 target_subject uuid := '00000000-0000-4000-8000-000000909003';
 stranger_subject uuid := '00000000-0000-4000-8000-000000909004';
 req_account uuid := '00000000-0000-4000-8000-000000909101';
 req_order uuid := '00000000-0000-4000-8000-000000909102';
 req_store uuid := '00000000-0000-4000-8000-000000909103';
 req_revoke uuid := '00000000-0000-4000-8000-000000909104';
 r jsonb;
 r_replay jsonb;
 g_id bigint;
BEGIN
 -- Reject out-of-bounds TTL values.
 IF identity.grant_support_temporary_access(op_subject, gen_random_uuid(), 909002, 909003, 'account', 909003, 59, 'TTL below minimum') <> '400'::jsonb THEN
  RAISE EXCEPTION 'TTL below minimum must return 400';
 END IF;
 IF identity.grant_support_temporary_access(op_subject, gen_random_uuid(), 909002, 909003, 'account', 909003, 14401, 'TTL above maximum') <> '400'::jsonb THEN
  RAISE EXCEPTION 'TTL above maximum must return 400';
 END IF;
 IF identity.grant_support_temporary_access(op_subject, gen_random_uuid(), 909002, 909003, 'global', 909003, 300, 'Invalid scope') <> '400'::jsonb THEN
  RAISE EXCEPTION 'Invalid scopeKind must return 400';
 END IF;

 -- Unauthorized actor cannot grant access for another person.
 IF identity.grant_support_temporary_access(stranger_subject, gen_random_uuid(), 909002, 909003, 'account', 909003, 300, 'Unauthorized grant') <> '403'::jsonb THEN
  RAISE EXCEPTION 'Unauthorized actor grant must return 403';
 END IF;

 -- Operator grants account and order read-only temporary access.
 r := identity.grant_support_temporary_access(op_subject, req_account, 909002, 909003, 'account', 909003, 1800, 'Account ticket review');
 IF r->>'state' IS DISTINCT FROM 'active' OR r->>'readOnly' IS DISTINCT FROM 'true'
  OR r->>'scopeKind' IS DISTINCT FROM 'account' OR (r->>'scopeId')::bigint <> 909003
  OR (r->>'revision')::bigint <> 1 THEN
  RAISE EXCEPTION 'Unexpected account grant response: %', r;
 END IF;
 g_id := (r->>'id')::bigint;

 -- Idempotent grant replay returns same grant; conflicting replay returns 409.
 r_replay := identity.grant_support_temporary_access(op_subject, req_account, 909002, 909003, 'account', 909003, 1800, 'Account ticket review');
 IF r_replay <> r THEN
  RAISE EXCEPTION 'Idempotent grant replay mismatch: % vs %', r_replay, r;
 END IF;
 IF identity.grant_support_temporary_access(op_subject, req_account, 909002, 909003, 'account', 909003, 1800, 'Different reason') <> '409'::jsonb THEN
  RAISE EXCEPTION 'Conflicting grant replay must return 409';
 END IF;

 r := identity.grant_support_temporary_access(op_subject, req_order, 909002, 909003, 'order', 555, 600, 'Order delivery review');
 IF r->>'scopeKind' IS DISTINCT FROM 'order' OR r->>'readOnly' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Order grant failed: %', r;
 END IF;
 IF identity.grant_support_temporary_access(op_subject, req_store, 909002, 909003, 'store', 777, 900, 'Store catalog review') <> '403'::jsonb OR
  identity.verify_support_temporary_access(support_subject, 'store', 777) <> '403'::jsonb THEN
  RAISE EXCEPTION 'Generic Store access must be denied';
 END IF;

 -- Verify returns active grant for authorized support person and 403 for others/wrong scope.
 r := identity.verify_support_temporary_access(support_subject, 'account', 909003);
 IF (r->>'id')::bigint <> g_id OR r->>'state' IS DISTINCT FROM 'active' OR r->>'readOnly' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Verify active grant failed: %', r;
 END IF;
 IF identity.verify_support_temporary_access(stranger_subject, 'account', 909003) <> '403'::jsonb THEN
  RAISE EXCEPTION 'Stranger verify must return 403';
 END IF;
 IF identity.verify_support_temporary_access(support_subject, 'order', 999) <> '403'::jsonb THEN
  RAISE EXCEPTION 'Unscoped order verify must return 403';
 END IF;

 -- List shows grants to operator and scoped parties, not unrelated stranger.
 IF jsonb_array_length(identity.list_support_temporary_access(op_subject)) < 2 THEN
  RAISE EXCEPTION 'Operator list must include all created grants';
 END IF;
 IF jsonb_array_length(identity.list_support_temporary_access(stranger_subject)) <> 0 THEN
  RAISE EXCEPTION 'Stranger list must be empty';
 END IF;

 -- Unauthorized revoke returns 403; stale expectedRevision returns 409.
 IF identity.revoke_support_temporary_access(stranger_subject, g_id, 1, gen_random_uuid(), 'Unauthorized revoke') <> '403'::jsonb THEN
  RAISE EXCEPTION 'Unauthorized revoke must return 403';
 END IF;
 IF identity.revoke_support_temporary_access(op_subject, g_id, 2, gen_random_uuid(), 'Stale revision revoke') <> '409'::jsonb THEN
  RAISE EXCEPTION 'Stale revision revoke must return 409';
 END IF;

 -- Valid revoke succeeds, replay is idempotent, and verify subsequently fails with 403.
 r := identity.revoke_support_temporary_access(target_subject, g_id, 1, req_revoke, 'Issue resolved');
 IF r->>'state' IS DISTINCT FROM 'revoked' OR (r->>'revision')::bigint <> 2 OR r->>'revokedAt' IS NULL THEN
  RAISE EXCEPTION 'Revoke failed: %', r;
 END IF;
 r_replay := identity.revoke_support_temporary_access(target_subject, g_id, 1, req_revoke, 'Issue resolved');
 IF r_replay <> r THEN
  RAISE EXCEPTION 'Idempotent revoke replay mismatch: % vs %', r_replay, r;
 END IF;
 IF identity.verify_support_temporary_access(support_subject, 'account', 909003) <> '403'::jsonb THEN
  RAISE EXCEPTION 'Revoked grant must fail verify with 403';
 END IF;
END;
$test$;
COMMIT;
