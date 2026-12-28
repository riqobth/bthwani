BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (916010);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('00000000-0000-4000-8000-000000916010',916010);
INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (916010,916010,'active');
INSERT INTO fulfillment.captains(person_id,active,availability_revision) VALUES (916010,true,1);
SET LOCAL session_replication_role=replica;
UPDATE mobility.rides SET status='cancelled',captain_person_id=916010
 WHERE request_id='00000000-0000-4000-8000-000000916003';
SET LOCAL session_replication_role=origin;
SELECT set_config('bthwani.test_ride',(SELECT id::text FROM mobility.rides
 WHERE request_id='00000000-0000-4000-8000-000000916003'),true);
SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE
 passenger uuid := '00000000-0000-4000-8000-000000916002';
 other_person uuid := '00000000-0000-4000-8000-000000902001';
 operator uuid := '00000000-0000-4000-8000-000000916010';
 key uuid := '00000000-0000-4000-8000-000000916020';
 ride bigint := current_setting('bthwani.test_ride')::bigint;
 created jsonb; replay jsonb; detail jsonb;
BEGIN
 IF support.create_ride_case(other_person,ride,key,'Lost item','Details') <> '404'::jsonb THEN
  RAISE EXCEPTION 'Another passenger could create a case'; END IF;
 created:=support.create_ride_case(passenger,ride,key,'Lost item','Details');
 IF (created->>'rideId')::bigint IS DISTINCT FROM ride OR created->'orderId' IS DISTINCT FROM 'null'::jsonb
  OR created ? 'pickupAddress' OR created ? 'captainPhone' THEN RAISE EXCEPTION 'Invalid ride case: %',created; END IF;
 replay:=support.create_ride_case(passenger,ride,key,'Lost item','Details');
 IF created IS DISTINCT FROM replay THEN RAISE EXCEPTION 'Ride case replay changed'; END IF;
 IF support.create_ride_case(passenger,ride,key,'Lost item','Different') <> '409'::jsonb OR
    support.create_case(passenger,1,key,'Lost item','Details',NULL) <> '409'::jsonb THEN
  RAISE EXCEPTION 'Conflicting support request accepted'; END IF;
 IF support.read_case(other_person,false,(created->>'id')::bigint,NULL) <> '404'::jsonb THEN
  RAISE EXCEPTION 'Another passenger could read a case'; END IF;
 detail:=support.read_case(operator,true,(created->>'id')::bigint,NULL);
 IF detail#>>'{case,rideId}' IS DISTINCT FROM ride::text THEN RAISE EXCEPTION 'Operator lost ride reference'; END IF;
END;
$test$;
ROLLBACK;
