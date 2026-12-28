-- Synthetic Store owner and employee for the isolated database verifier.
BEGIN;
INSERT INTO identity.people(id) VALUES (908001),(908002),(908003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000908001',908001),
 ('00000000-0000-4000-8000-000000908003',908003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (908001,908001,'active');
INSERT INTO merchants.stores(id,name) VALUES (908001,'Synthetic staff Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (908001,908001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (908001,908001);
SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE
 owner_subject uuid := '00000000-0000-4000-8000-000000908001';
 other_subject uuid := '00000000-0000-4000-8000-000000908003';
 result jsonb;
BEGIN
 IF identity.grant_store_staff(other_subject,908001,908002,'orders',0) IS NOT NULL THEN
  RAISE EXCEPTION 'A non-owner changed a Store grant';
 END IF;
 result:=identity.grant_store_staff(owner_subject,908001,908002,'orders',0);
 IF result->>'revision' IS DISTINCT FROM '1' OR result->>'active' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Initial grant failed';
 END IF;
 BEGIN
  PERFORM identity.grant_store_staff(owner_subject,908001,908002,'catalog',0);
  RAISE EXCEPTION 'A stale creation changed the grant';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 result:=identity.grant_store_staff(owner_subject,908001,908002,'catalog',1);
 IF result->>'revision' IS DISTINCT FROM '2' OR result->>'role' IS DISTINCT FROM 'catalog' THEN
  RAISE EXCEPTION 'Role change failed';
 END IF;
 result:=identity.revoke_store_staff(owner_subject,908001,908002,2);
 IF result->>'revision' IS DISTINCT FROM '3' OR result->>'active' IS DISTINCT FROM 'false' THEN
  RAISE EXCEPTION 'Revocation failed';
 END IF;
 BEGIN
  PERFORM identity.grant_store_staff(owner_subject,908001,908002,'orders',2);
  RAISE EXCEPTION 'A stale grant reactivated access';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 BEGIN
  PERFORM identity.revoke_store_staff(owner_subject,908001,908002,NULL);
  RAISE EXCEPTION 'A missing revision was accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 result:=identity.grant_store_staff(owner_subject,908001,908002,'orders',3);
 IF result->>'revision' IS DISTINCT FROM '4' OR result->>'active' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Explicit reactivation failed';
 END IF;
END;
$test$;
RESET ROLE;
COMMIT;
