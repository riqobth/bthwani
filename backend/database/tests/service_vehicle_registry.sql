\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;

-- Synthetic identities and explicitly provisioned review authority.
INSERT INTO identity.people(id) VALUES (99601),(99602),(99603),(99604);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99601000-0000-4000-8000-000000000001',99601),
 ('99602000-0000-4000-8000-000000000001',99602),
 ('99603000-0000-4000-8000-000000000001',99603),
 ('99604000-0000-4000-8000-000000000001',99604);
INSERT INTO fulfillment.captains(person_id,active) VALUES (99601,true),(99602,true);
INSERT INTO operators.operators(id,person_id,state) VALUES (99603,99603,'active'),(99604,99604,'active');
INSERT INTO fulfillment.vehicle_registry_reviewers(person_id) VALUES (99603);
INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label) VALUES ('synthetic_registry','Synthetic registry');

DO $$
DECLARE
 c uuid:='99601000-0000-4000-8000-000000000001';
 other uuid:='99602000-0000-4000-8000-000000000001';
 op uuid:='99603000-0000-4000-8000-000000000001';
 unauthorized uuid:='99604000-0000-4000-8000-000000000001';
 key uuid:=gen_random_uuid(); reg jsonb; v jsonb; p jsonb; sel jsonb; legacy jsonb;
 id1 bigint; id2 bigint; id_legacy bigint; i integer; first_page jsonb; older_page jsonb;
BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.registered_vehicles','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_registry_reviewers','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_registry_commands','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege('scope_runtime','fulfillment.vehicle_registry_reviewer(uuid)','EXECUTE');
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 p:=fulfillment.list_registered_vehicles(c,NULL);
 ASSERT p->'items'='[]'::jsonb AND p->'selection'='{"vehicleId":null,"revision":0}'::jsonb;
 BEGIN
   PERFORM fulfillment.list_vehicle_registry_reviews(unauthorized,NULL);
   ASSERT false,'unprovisioned review list';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
   PERFORM fulfillment.list_vehicle_identity_authorities(unauthorized);
   ASSERT false,'unprovisioned authority list';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 ASSERT fulfillment.list_vehicle_identity_authorities(op)->0->>'namespace'='synthetic_registry';
 ASSERT fulfillment.register_vehicle(op,gen_random_uuid(),'car','A','Model','Blue') IS NULL;

 reg:=fulfillment.register_vehicle(c,key,'car','PLATE','Model','Blue');
 id1:=(reg->>'id')::bigint;
 ASSERT reg->>'verificationState'='pending' AND (reg->>'revision')::bigint=1 AND (reg->>'identityRevision')::bigint=1;
 ASSERT fulfillment.register_vehicle(c,key,'car','PLATE','Model','Blue')=reg;
 BEGIN
   PERFORM fulfillment.register_vehicle(c,key,'car','OTHER','Model','Blue');
   ASSERT false,'conflicting request identity';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT fulfillment.update_registered_vehicle(other,gen_random_uuid(),id1,1,'car','X','Model','Blue') IS NULL;
 ASSERT fulfillment.select_registered_vehicle(other,gen_random_uuid(),id1,0) IS NULL;
 BEGIN
   PERFORM fulfillment.select_registered_vehicle(c,gen_random_uuid(),id1,0);
   ASSERT false,'pending selection';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
   PERFORM fulfillment.review_registered_vehicle(unauthorized,gen_random_uuid(),id1,1,'verified','','synthetic_registry','ABC001',NULL);
   ASSERT false,'unprovisioned review';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 ASSERT fulfillment.review_registered_vehicle(op,gen_random_uuid(),9007199254740991,1,'rejected','Missing',NULL,NULL,NULL) IS NULL;
 v:=fulfillment.review_registered_vehicle(op,gen_random_uuid(),id1,1,'verified','','synthetic_registry','ABC001',NULL);
 ASSERT v->>'verificationState'='verified' AND (v->>'revision')::bigint=2;
 key:=gen_random_uuid();
 sel:=fulfillment.select_registered_vehicle(c,key,id1,0);
 ASSERT sel=jsonb_build_object('vehicleId',id1,'revision',1);
 ASSERT fulfillment.select_registered_vehicle(c,key,id1,0)=sel;
 v:=fulfillment.update_registered_vehicle(c,gen_random_uuid(),id1,2,'car','PLATE','Model','Red');
 ASSERT (v->>'revision')::bigint=3 AND (v->>'identityRevision')::bigint=1 AND v->>'verificationState'='verified';
 ASSERT fulfillment.list_registered_vehicles(c,NULL)->'selection'=sel;
 v:=fulfillment.update_registered_vehicle(c,gen_random_uuid(),id1,3,'car','NEWPLATE','Model','Red');
 ASSERT (v->>'revision')::bigint=4 AND (v->>'identityRevision')::bigint=2 AND v->>'verificationState'='pending';
 ASSERT fulfillment.list_registered_vehicles(c,NULL)->'selection'='{"vehicleId":null,"revision":2}'::jsonb;
 -- Identity edits and rejection must preserve the original permanent key.
 BEGIN
   PERFORM fulfillment.review_registered_vehicle(op,gen_random_uuid(),id1,4,'verified','','synthetic_registry','OTHERKEY',NULL);
   ASSERT false,'identity key cannot change after an edit';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 v:=fulfillment.review_registered_vehicle(op,gen_random_uuid(),id1,4,'rejected','Needs evidence',NULL,NULL,NULL);
 ASSERT (v->>'revision')::bigint=5;
 BEGIN
   PERFORM fulfillment.review_registered_vehicle(op,gen_random_uuid(),id1,5,'verified','','synthetic_registry','OTHERKEY',NULL);
   ASSERT false,'identity key cannot change after rejection';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 v:=fulfillment.review_registered_vehicle(op,gen_random_uuid(),id1,5,'verified','','synthetic_registry','ABC001',NULL);
 ASSERT (v->>'revision')::bigint=6;
 BEGIN
   PERFORM fulfillment.review_registered_vehicle(op,gen_random_uuid(),id1,4,'rejected','Stale',NULL,NULL,NULL);
   ASSERT false,'stale revision';
 EXCEPTION WHEN serialization_failure THEN NULL; END;

 -- A second Captain may submit the same plate. Plate equality never proves
 -- identity. Review can link a duplicate to the same trusted permanent key.
 v:=fulfillment.register_vehicle(other,gen_random_uuid(),'car','NEWPLATE','Model','Red');
 id2:=(v->>'id')::bigint;
 BEGIN
   PERFORM fulfillment.review_registered_vehicle(op,gen_random_uuid(),id2,1,'verified','','synthetic_registry','ABC001',NULL);
   ASSERT false,'duplicate identity cannot be verified again';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 v:=fulfillment.review_registered_vehicle(op,gen_random_uuid(),id2,1,'duplicate','Already registered',
    'synthetic_registry','ABC001',id1);
 ASSERT v->>'verificationState'='duplicate' AND (v->>'canonicalVehicleId')::bigint=id1;
 p:=fulfillment.list_registered_vehicles(other,NULL);
 ASSERT p->'items'->0->'canonicalVehicleId'='null'::jsonb,'foreign canonical identity is private';
 BEGIN
   PERFORM fulfillment.select_registered_vehicle(other,gen_random_uuid(),id2,0);
   ASSERT false,'duplicate selection';
 EXCEPTION WHEN serialization_failure THEN NULL; END;

 -- Legacy writes remain usable and synchronize provisional registry records.
 legacy:=fulfillment.upsert_captain_vehicle(other,'motorcycle','LEGACY','Bike','Blue',0);
 p:=fulfillment.list_registered_vehicles(other,NULL);
 id_legacy:=(p->'items'->0->>'id')::bigint;
 ASSERT p->'items'->0->>'plateNumber'='LEGACY';
 v:=fulfillment.review_registered_vehicle(op,gen_random_uuid(),id_legacy,1,'verified','','synthetic_registry','LEGACY001',NULL);
 sel:=fulfillment.select_registered_vehicle(other,gen_random_uuid(),id_legacy,0);
 legacy:=fulfillment.upsert_captain_vehicle(other,'motorcycle','LEGACY2','Bike','Blue',1);
 p:=fulfillment.list_registered_vehicles(other,NULL);
 ASSERT (p->'items'->0->>'id')::bigint=id_legacy
    AND (p->'items'->0->>'identityRevision')::bigint=2
    AND p->'items'->0->>'verificationState'='pending'
    AND p->'selection'='{"vehicleId":null,"revision":2}'::jsonb;
 BEGIN
   PERFORM fulfillment.review_registered_vehicle(op,gen_random_uuid(),id_legacy,3,'verified','','synthetic_registry','NEWKEY',NULL);
   ASSERT false,'legacy edit cannot detach permanent key';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 -- New edits to imported vehicles also update the legacy projection.
 v:=fulfillment.update_registered_vehicle(other,gen_random_uuid(),id_legacy,3,'motorcycle','LEGACY3','Bike','Green');
 ASSERT (v->>'revision')::bigint=4 AND (v->>'identityRevision')::bigint=3;
 ASSERT fulfillment.get_captain_vehicle(other)->>'plateNumber'='LEGACY3';

 FOR i IN 1..52 LOOP
   PERFORM fulfillment.register_vehicle(c,gen_random_uuid(),'bicycle','B'||i,'Model','Blue');
 END LOOP;
 first_page:=fulfillment.list_registered_vehicles(c,NULL);
 ASSERT jsonb_array_length(first_page->'items')=50 AND (first_page->>'more')::boolean;
 older_page:=fulfillment.list_registered_vehicles(c,(first_page->'items'->49->>'id')::bigint);
 ASSERT jsonb_array_length(older_page->'items')=3 AND NOT (older_page->>'more')::boolean;
 EXECUTE 'RESET ROLE';
 ASSERT (SELECT count(*) FROM fulfillment.vehicle_registry_history WHERE vehicle_id=id1)=6;
 ASSERT (SELECT identity_reference FROM fulfillment.registered_vehicles WHERE id=id1)='ABC001';
 ASSERT (SELECT identity_reference FROM fulfillment.registered_vehicles WHERE id=id_legacy)='LEGACY001';
 UPDATE fulfillment.vehicle_registry_reviewers SET active=false WHERE person_id=99603;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 BEGIN
   PERFORM fulfillment.list_vehicle_registry_reviews(op,NULL);
   ASSERT false,'revoked list';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
   PERFORM fulfillment.review_registered_vehicle(op,gen_random_uuid(),id1,6,'rejected','Revoked',NULL,NULL,NULL);
   ASSERT false,'revoked review';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$$;
ROLLBACK;
