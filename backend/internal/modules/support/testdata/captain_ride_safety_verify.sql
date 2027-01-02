BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (916010),(916012);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000916010',916010),('00000000-0000-4000-8000-000000916012',916012);
INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (916010,916010,'active');
INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES (916010,true,1,'passenger'),(916012,true,1,'passenger');
SET LOCAL session_replication_role=replica;
UPDATE mobility.rides SET status='in_progress',captain_person_id=916010
 WHERE request_id='00000000-0000-4000-8000-000000916003';
SET LOCAL session_replication_role=origin;
SELECT set_config('bthwani.test_ride',(SELECT id::text FROM mobility.rides
 WHERE request_id='00000000-0000-4000-8000-000000916003'),true);
SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE
 captain uuid:='00000000-0000-4000-8000-000000916010';
 other uuid:='00000000-0000-4000-8000-000000916012';
 passenger uuid:='00000000-0000-4000-8000-000000916002';
 key uuid:='00000000-0000-4000-8000-000000916020'; reply_key uuid:='00000000-0000-4000-8000-000000916021';
 ride bigint:=current_setting('bthwani.test_ride')::bigint;
 c jsonb; id bigint; msg jsonb; page jsonb;
BEGIN
 IF support.create_captain_ride_case(other,ride,key,'Safety','Help')<>'404'::jsonb OR
    support.create_captain_ride_case(passenger,ride,key,'Safety','Help')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unassigned or non-Captain reporter accepted'; END IF;
 c:=support.create_captain_ride_case(captain,ride,key,'Safety','Help');
 id:=(c->>'id')::bigint;
 IF c->>'reporterRole' IS DISTINCT FROM 'captain' OR (c->>'rideId')::bigint IS DISTINCT FROM ride
 THEN RAISE EXCEPTION 'Invalid Captain case %',c; END IF;
 IF support.create_captain_ride_case(captain,ride,key,'Safety','Help') IS DISTINCT FROM c OR
    support.create_captain_ride_case(captain,ride,key,'Safety','Changed')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Invalid replay'; END IF;
 IF support.read_case(captain,false,id,NULL)<>'404'::jsonb OR support.reply(captain,false,id,gen_random_uuid(),'No')<>'404'::jsonb OR
    support.read_captain_ride_case(other,id,NULL)<>'404'::jsonb OR support.reply_captain_ride_case(other,id,gen_random_uuid(),'No')<>'404'::jsonb OR
    support.captain_ride_case_by_request(other,key)<>'404'::jsonb OR
    jsonb_array_length(support.customer_cases(captain,NULL,NULL)->'items')<>0
 THEN RAISE EXCEPTION 'Reporter isolation failed'; END IF;
 IF support.captain_ride_case_by_request(captain,key) IS DISTINCT FROM c OR
    (support.captain_ride_cases(captain,ride,NULL)->'items'->0) IS DISTINCT FROM c
 THEN RAISE EXCEPTION 'Recovery or listing failed'; END IF;
 page:=support.read_case(captain,true,id,NULL);
 IF page#>>'{items,0,role}' IS DISTINCT FROM 'captain' THEN RAISE EXCEPTION 'Operator lost reporter'; END IF;
 msg:=support.reply(captain,true,id,gen_random_uuid(),'Support reply');
 page:=support.read_captain_ride_case(captain,id,NULL);
 IF page#>>'{items,0,body}' IS DISTINCT FROM 'Support reply' THEN RAISE EXCEPTION 'Operator reply missing'; END IF;
 msg:=support.reply_captain_ride_case(captain,id,reply_key,'Follow up');
 IF msg->>'role' IS DISTINCT FROM 'captain' OR support.reply_captain_ride_case(captain,id,reply_key,'Follow up') IS DISTINCT FROM msg OR
    support.reply_captain_ride_case(captain,id,reply_key,'Changed')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Captain reply replay failed'; END IF;
 IF support.captain_ride_reply_by_request(captain,id,reply_key) IS DISTINCT FROM msg OR
    support.captain_ride_reply_by_request(other,id,reply_key)<>'404'::jsonb OR
    support.captain_ride_reply_by_request(captain,id+1,reply_key)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Reply recovery isolation failed'; END IF;
 PERFORM support.escalate(captain,id,gen_random_uuid(),'Review');
 c:=support.resolve(captain,id,'Resolved');
 IF c->>'state' IS DISTINCT FROM 'resolved' OR support.reply_captain_ride_case(captain,id,gen_random_uuid(),'Late')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Resolution failed'; END IF;
END;
$test$;
RESET ROLE;
SET LOCAL session_replication_role=replica;
UPDATE mobility.rides SET status='cancelled',captain_person_id=NULL WHERE id=current_setting('bthwani.test_ride')::bigint;
SET LOCAL session_replication_role=origin;
DO $immutable$
DECLARE c bigint;
BEGIN
 SELECT id INTO c FROM support.cases WHERE captain_person_id=916010;
 BEGIN
  UPDATE support.cases SET ride_id=NULL WHERE id=c;
  RAISE EXCEPTION 'Ride reference changed';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  UPDATE support.cases SET captain_person_id=916012 WHERE id=c;
  RAISE EXCEPTION 'Captain reference changed';
 EXCEPTION WHEN check_violation THEN NULL; END;
END;
$immutable$;
SET LOCAL ROLE scope_runtime;
DO $ended$
DECLARE captain uuid:='00000000-0000-4000-8000-000000916010'; key uuid:='00000000-0000-4000-8000-000000916020';
 ride bigint:=current_setting('bthwani.test_ride')::bigint;
BEGIN
 IF support.captain_ride_case_by_request(captain,key)->>'state' IS DISTINCT FROM 'resolved' OR
    support.create_captain_ride_case(captain,ride,key,'Safety','Help')->>'state' IS DISTINCT FROM 'resolved' OR
    support.create_captain_ride_case(captain,ride,gen_random_uuid(),'Safety','Help')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Ended ride recovery failed'; END IF;
END;
$ended$;
ROLLBACK;
