BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000902002',902002) ON CONFLICT DO NOTHING;
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002) ON CONFLICT DO NOTHING;
SET LOCAL session_replication_role=origin;
DO $$
DECLARE profile bigint; revision bigint;
BEGIN
 SELECT d.revision INTO STRICT profile FROM merchants.store_drafts d WHERE d.store_id=902002;
 revision:=merchants.set_store_discovery_location('00000000-0000-4000-8000-000000902002',902002,0,profile,15.3,44.2);
 IF revision<>1 OR merchants.set_store_discovery_location(
  '00000000-0000-4000-8000-000000902002',902002,revision,profile,15.4,44.3)<>2 THEN
  RAISE EXCEPTION 'Could not prepare Store location review';
 END IF;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF NOT EXISTS(SELECT FROM operators.store_discovery_locations
  WHERE store_id=902002 AND revision=2 AND latitude=15.3 AND longitude=44.2
   AND pending_latitude=15.4 AND pending_longitude=44.3) THEN
  RAISE EXCEPTION 'Operator Store location projection is unavailable or incomplete';
 END IF;
END $$;
RESET ROLE;
ROLLBACK;
