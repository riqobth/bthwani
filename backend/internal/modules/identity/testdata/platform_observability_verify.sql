BEGIN;
INSERT INTO identity.people(id) VALUES (918001),(918002),(918003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000918001',918001),
 ('00000000-0000-4000-8000-000000918002',918002),
 ('00000000-0000-4000-8000-000000918003',918003);
INSERT INTO operators.operators(id,person_id,state) VALUES
 (918001,918001,'active'),(918002,918002,'active');
INSERT INTO identity.platform_observability_grants(person_id) VALUES (918001),(918003);
INSERT INTO developer.grants(person_id,capability) VALUES (918002,'diagnostics_read');
DO $$
BEGIN
 IF NOT identity.authorize_platform_observability('00000000-0000-4000-8000-000000918001')
  OR identity.authorize_platform_observability('00000000-0000-4000-8000-000000918002')
  OR identity.authorize_platform_observability('00000000-0000-4000-8000-000000918003') THEN
  RAISE EXCEPTION 'Platform grant isolation failed';
 END IF;
 IF (SELECT count(*) FROM identity.platform_observability_reads WHERE person_id=918001)<>1 THEN
  RAISE EXCEPTION 'Authorized read not audited';
 END IF;
 UPDATE identity.platform_observability_grants SET revoked_at=clock_timestamp() WHERE person_id=918001;
 IF identity.authorize_platform_observability('00000000-0000-4000-8000-000000918001') THEN
  RAISE EXCEPTION 'Revoked platform grant accepted';
 END IF;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 BEGIN
  PERFORM 1 FROM identity.platform_observability_grants;
  RAISE EXCEPTION 'Runtime can read private platform grants directly';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
END;
$$;
ROLLBACK;
