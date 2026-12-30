BEGIN;
SET LOCAL session_replication_role = replica;
INSERT INTO identity.people(id) VALUES (945001),(945002),(945003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000945001',945001),
 ('00000000-0000-4000-8000-000000945002',945002),
 ('00000000-0000-4000-8000-000000945003',945003);
INSERT INTO operators.operators(id,person_id,state) VALUES(945001,945001,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(945002,945002,'active');
INSERT INTO merchants.stores(id,name) VALUES(945002,'Synthetic loyalty store'),(945003,'Other synthetic store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(945002,945002),(945003,945002);
INSERT INTO merchants.store_availability(store_id) VALUES(945002),(945003);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at) VALUES
 (945002,'00000000-0000-4000-8000-000000945012','Synthetic loyalty store','City','Address','published',now()),
 (945003,'00000000-0000-4000-8000-000000945013','Other synthetic store','City','Address','published',now());
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(945002,945002);
SET LOCAL session_replication_role = origin;

DO $test$
DECLARE
 op uuid := '00000000-0000-4000-8000-000000945001';
 merchant uuid := '00000000-0000-4000-8000-000000945002';
 outsider uuid := '00000000-0000-4000-8000-000000945003';
 result jsonb;
 original jsonb;
 request_key uuid := '00000000-0000-4000-8000-000000945099';
 rejected boolean;
BEGIN
 IF promotions.read_loyalty_program(op,'platform',NULL) IS NOT NULL THEN
  RAISE EXCEPTION 'unexpected preconfigured platform program';
 END IF;
 rejected := false;
 BEGIN
  PERFORM promotions.write_loyalty_program(merchant,gen_random_uuid(),'platform',NULL,0,true,'YER',1,100,ARRAY[945002]::bigint[],'platform');
 EXCEPTION WHEN insufficient_privilege THEN rejected := true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'merchant changed platform program'; END IF;
 rejected := false;
 BEGIN
  PERFORM promotions.write_loyalty_program(outsider,gen_random_uuid(),'store',945002,0,true,'YER',1,100,ARRAY[945002]::bigint[],'store');
 EXCEPTION WHEN insufficient_privilege THEN rejected := true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'outsider changed Store program'; END IF;
 rejected := false;
 BEGIN
  PERFORM promotions.write_loyalty_program(op,gen_random_uuid(),'platform',NULL,0,true,'YER',1,100,ARRAY[945002,999999999]::bigint[],'platform');
 EXCEPTION WHEN invalid_parameter_value THEN rejected := true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'unknown eligible Store accepted'; END IF;
 result := promotions.write_loyalty_program(op,request_key,'platform',NULL,0,true,'YER',1,100,ARRAY[945003,945002]::bigint[],'platform');
 original := result;
 IF (result->>'revision')::bigint <> 1 OR result->'eligibleStoreIds' <> '[945002,945003]'::jsonb
    OR result->>'fundingParty' <> 'platform' THEN RAISE EXCEPTION 'bad platform revision: %',result; END IF;
 rejected := false;
 BEGIN
  PERFORM promotions.write_loyalty_program(op,gen_random_uuid(),'platform',NULL,0,false,'YER',1,100,ARRAY[945002]::bigint[],'platform');
 EXCEPTION WHEN serialization_failure THEN rejected := true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'stale revision accepted'; END IF;
 result := promotions.write_loyalty_program(op,request_key,'platform',NULL,0,true,'YER',1,100,ARRAY[945002,945003]::bigint[],'platform');
 IF result <> original THEN RAISE EXCEPTION 'request replay changed'; END IF;
 rejected := false;
 BEGIN
  PERFORM promotions.write_loyalty_program(op,request_key,'platform',NULL,0,true,'YER',2,100,ARRAY[945002,945003]::bigint[],'platform');
 EXCEPTION WHEN serialization_failure THEN rejected := true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'request reuse accepted'; END IF;
 rejected := false;
 BEGIN
  PERFORM promotions.write_loyalty_program(op,gen_random_uuid(),'platform',NULL,0,true,'YER',1,100,ARRAY[945002]::bigint[],'store');
 EXCEPTION WHEN invalid_parameter_value THEN rejected := true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'mismatched funding accepted'; END IF;
 result := promotions.write_loyalty_program(merchant,gen_random_uuid(),'store',945002,0,true,'YER',2,100,ARRAY[945002]::bigint[],'store');
 IF result->>'fundingParty' <> 'store' THEN RAISE EXCEPTION 'wrong funding'; END IF;
 result := promotions.write_loyalty_program(merchant,gen_random_uuid(),'store',945002,1,false,'YER',2,100,ARRAY[945002]::bigint[],'store');
 IF (result->>'active')::boolean OR (result->>'revision')::bigint <> 2
    OR (SELECT count(*) FROM promotions.loyalty_program_revisions WHERE program_scope='store' AND store_id=945002) <> 2
 THEN RAISE EXCEPTION 'stop lost revision history'; END IF;
 rejected := false;
 BEGIN
  UPDATE promotions.loyalty_program_revisions SET active=false WHERE program_scope='platform';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN rejected := true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'revision history mutable'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=945002 AND store_id=945002;
 rejected := false;
 BEGIN
  PERFORM promotions.read_loyalty_program(merchant,'store',945002);
 EXCEPTION WHEN insufficient_privilege THEN rejected := true;
 END;
 IF NOT rejected THEN RAISE EXCEPTION 'revoked access still allowed'; END IF;
END;
$test$;
ROLLBACK;
