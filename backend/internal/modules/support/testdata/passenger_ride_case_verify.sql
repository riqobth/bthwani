BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (916010);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('00000000-0000-4000-8000-000000916010',916010);
INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (916010,916010,'active');
INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES (916010,true,1,'passenger');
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
 detail:=support.operator_service_queue(operator,NULL,'all','rides');
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(detail->'items') c WHERE c->>'id'=created->>'id') OR
  EXISTS(SELECT FROM jsonb_array_elements(support.operator_service_queue(operator,NULL,'all','shopping')->'items') c WHERE c->>'id'=created->>'id') OR
  support.operator_service_queue(passenger,NULL,'all','rides')<>'404'::jsonb OR
  support.operator_service_queue(operator,NULL,'all','unknown')<>'400'::jsonb
 THEN RAISE EXCEPTION 'Service support queue scope or authorization failed'; END IF;
END;
$test$;
RESET ROLE;
SET LOCAL session_replication_role=replica;
UPDATE mobility.rides SET status='in_progress',captain_person_id=916010
 WHERE id=current_setting('bthwani.test_ride')::bigint;
SET LOCAL session_replication_role=origin;
SET LOCAL ROLE scope_runtime;
DO $active$
DECLARE
 passenger uuid := '00000000-0000-4000-8000-000000916002';
 other_person uuid := '00000000-0000-4000-8000-000000902001';
 ride bigint := current_setting('bthwani.test_ride')::bigint;
 created jsonb; request uuid := '00000000-0000-4000-8000-000000916021';
BEGIN
 created:=support.create_ride_case(passenger,ride,request,'Safety help','Please help');
 IF (created->>'rideId')::bigint IS DISTINCT FROM ride OR created ? 'captainPhone' OR created ? 'pickupAddress'
 THEN RAISE EXCEPTION 'Active safety case failed or exposed private data'; END IF;
 IF support.create_ride_case(other_person,ride,gen_random_uuid(),'Safety help','Please help')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Another customer opened active ride help'; END IF;
 IF support.ride_case_by_request(passenger,request) IS DISTINCT FROM created OR
    support.ride_case_by_request(other_person,request)<>'404'::jsonb OR
    support.ride_case_by_request(passenger,'00000000-0000-0000-0000-000000000000')<>'400'::jsonb
 THEN RAISE EXCEPTION 'Ride case recovery was not scoped'; END IF;
END;
$active$;
RESET ROLE;
SET LOCAL session_replication_role=replica;
UPDATE mobility.rides SET status='cancelled',captain_person_id=NULL
 WHERE id=current_setting('bthwani.test_ride')::bigint;
SET LOCAL session_replication_role=origin;
SET LOCAL ROLE scope_runtime;
DO $unassigned$
BEGIN
 IF support.ride_case_by_request('00000000-0000-4000-8000-000000916002',
  '00000000-0000-4000-8000-000000916021')->>'subject' IS DISTINCT FROM 'Safety help'
 THEN RAISE EXCEPTION 'Recorded case unavailable after unassignment'; END IF;
 IF support.create_ride_case('00000000-0000-4000-8000-000000916002',
  current_setting('bthwani.test_ride')::bigint,gen_random_uuid(),'Safety help','Please help')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unassigned ride accepted help'; END IF;
END;
$unassigned$;
ROLLBACK;
