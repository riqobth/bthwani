-- Synthetic agreement lifecycle. No financial postings are authorized by this fixture.
BEGIN;
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (926421),(926422),(926423),(926424);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000926421',926421),
 ('00000000-0000-4000-8000-000000926422',926422),
 ('00000000-0000-4000-8000-000000926423',926423),
 ('00000000-0000-4000-8000-000000926424',926424);
INSERT INTO operators.operators(id,person_id,state) VALUES
 (926421,926421,'active'),(926422,926422,'active'),(926423,926423,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (926422,926422,'active');
INSERT INTO merchants.stores(id,name) VALUES (926422,'Synthetic funding store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (926422,926422);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (926422,926422);
SET session_replication_role=origin;
DO $test$
DECLARE proposer uuid:='00000000-0000-4000-8000-000000926421';
 owner_subject uuid:='00000000-0000-4000-8000-000000926422';
 reviewer uuid:='00000000-0000-4000-8000-000000926423';
 outsider uuid:='00000000-0000-4000-8000-000000926424';
 v1 uuid:='00000000-0000-4000-8000-000000926431';
 v2 uuid:='00000000-0000-4000-8000-000000926432';
 v3 uuid:='00000000-0000-4000-8000-000000926433';
 v4 uuid:='00000000-0000-4000-8000-000000926434';
 activation uuid:='00000000-0000-4000-8000-000000926441';
 r jsonb; consent jsonb; activated jsonb;
BEGIN
 IF finance.operator_delivery_funding(outsider,926422,'USD') <> '404'::jsonb
  OR finance.owner_delivery_funding(outsider,926422,'USD') <> '404'::jsonb
  OR finance.owner_delivery_funding(owner_subject,926422,'USD')->'versions' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Unauthorized or implicit history'; END IF;
 IF finance.checkout_delivery_funding(926422,'USD') IS NOT NULL THEN RAISE EXCEPTION 'Implicit agreement'; END IF;
 IF finance.propose_delivery_funding(outsider,926422,'USD',v1,NULL,'platform') <> '404'::jsonb
  OR finance.propose_delivery_funding(proposer,926422,'USD',v1,NULL,'unknown') <> '400'::jsonb
 THEN RAISE EXCEPTION 'Invalid proposal accepted'; END IF;
 r:=finance.propose_delivery_funding(proposer,926422,'USD',v1,NULL,'platform');
 IF r->>'versionId' IS DISTINCT FROM v1::text
  OR finance.propose_delivery_funding(proposer,926422,'USD',v1,NULL,'platform') IS DISTINCT FROM r
  OR finance.propose_delivery_funding(proposer,926422,'USD',v1,NULL,'store') <> '409'::jsonb
 THEN RAISE EXCEPTION 'Proposal replay conflict'; END IF;
 IF finance.activate_delivery_funding(reviewer,v1,activation) <> '409'::jsonb
  OR finance.consent_delivery_funding(outsider,926422,v1) <> '404'::jsonb
 THEN RAISE EXCEPTION 'Missing consent or unauthorized owner accepted'; END IF;
 consent:=finance.consent_delivery_funding(owner_subject,926422,v1);
 IF consent->>'evidenceRef' IS NULL OR finance.consent_delivery_funding(owner_subject,926422,v1) IS DISTINCT FROM consent
  OR finance.activate_delivery_funding(owner_subject,v1,activation) <> '409'::jsonb
 THEN RAISE EXCEPTION 'Consent or separation failed'; END IF;
 activated:=finance.activate_delivery_funding(proposer,v1,activation);
 IF activated->>'evidenceRef' IS NULL OR finance.activate_delivery_funding(proposer,v1,activation) IS DISTINCT FROM activated
  OR finance.activate_delivery_funding(reviewer,v1,activation) <> '409'::jsonb
 THEN RAISE EXCEPTION 'Activation replay failed'; END IF;
 r:=finance.owner_delivery_funding(owner_subject,926422,'USD');
 IF r->>'currentVersion' IS DISTINCT FROM v1::text OR r->'versions'->0->>'activated' IS DISTINCT FROM 'true'
  OR finance.operator_delivery_funding(reviewer,926422,'USD') IS DISTINCT FROM r
 THEN RAISE EXCEPTION 'Authorized history failed: %',r; END IF;
 r:=finance.checkout_delivery_funding(926422,'USD');
 IF r->>'versionId' IS DISTINCT FROM v1::text OR r->>'sponsor' IS DISTINCT FROM 'platform'
  OR r->>'scope' IS DISTINCT FROM 'synthetic_threshold_exemption'
  OR finance.checkout_delivery_funding(926422,'EUR') IS NOT NULL
 THEN RAISE EXCEPTION 'Scope readback failed: %',r; END IF;
 PERFORM finance.propose_delivery_funding(proposer,926422,'USD',v2,v1,'store');
 PERFORM finance.propose_delivery_funding(proposer,926422,'USD',v3,v1,'platform');
 PERFORM finance.propose_delivery_funding(proposer,926422,'USD',v4,v1,'platform');
 PERFORM finance.consent_delivery_funding(owner_subject,926422,v2);
 PERFORM finance.consent_delivery_funding(owner_subject,926422,v3);
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=926422 AND store_id=926422;
 IF finance.activate_delivery_funding(reviewer,v2,'00000000-0000-4000-8000-000000926442') <> '409'::jsonb
 THEN RAISE EXCEPTION 'Revoked consent owner activated'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=926422 AND store_id=926422;
 r:=finance.activate_delivery_funding(reviewer,v2,'00000000-0000-4000-8000-000000926442');
 IF r->>'evidenceRef' IS NULL OR finance.activate_delivery_funding(reviewer,v3,'00000000-0000-4000-8000-000000926443') <> '409'::jsonb
  OR finance.checkout_delivery_funding(926422,'USD')->>'sponsor' IS DISTINCT FROM 'store'
 THEN RAISE EXCEPTION 'CAS or replacement failed'; END IF;
 IF finance.consent_delivery_funding(owner_subject,926422,v4) <> '409'::jsonb
  OR finance.consent_delivery_funding(owner_subject,926422,v3)->>'evidenceRef' IS NULL
 THEN RAISE EXCEPTION 'Stale consent or recorded consent replay failed'; END IF;
 BEGIN
  UPDATE finance.delivery_funding_versions SET sponsor='store' WHERE id=v1;
  RAISE EXCEPTION 'Version was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  DELETE FROM finance.delivery_funding_consents WHERE version_id=v1;
  RAISE EXCEPTION 'Consent was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  DELETE FROM finance.delivery_funding_activations WHERE version_id=v1;
  RAISE EXCEPTION 'Activation was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $test$;
ROLLBACK;
