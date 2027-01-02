BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (917001),(917002);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000917001',917001),('00000000-0000-4000-8000-000000917002',917002);
INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (917001,917001,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until,availability_revision)
 VALUES (917002,true,clock_timestamp()+interval '1 hour',1);
SELECT public.prepare_test_captain(917002,'passenger');
DO $test$
DECLARE shift jsonb; ride bigint;
BEGIN
 SELECT id INTO STRICT ride FROM mobility.rides WHERE request_id='00000000-0000-4000-8000-000000916003';
 -- A selected offer lets this fixture reach the independent shift guard.
 INSERT INTO mobility.ride_fare_offers(ride_id,captain_id,amount_minor,ceiling_minor,currency,expires_at,selected_at)
 VALUES(ride,917002,30000,160000,'YER',clock_timestamp()+interval '2 minutes',clock_timestamp());
 IF NOT fulfillment.captain_shift_allows_assignment(917002) THEN RAISE EXCEPTION 'manual availability rejected'; END IF;
 shift:=fulfillment.schedule_captain_shift('00000000-0000-4000-8000-000000917001',917002,
  clock_timestamp()+interval '1 hour',clock_timestamp()+interval '2 hours',NULL);
 IF shift->>'state' IS DISTINCT FROM 'scheduled' OR fulfillment.captain_shift_allows_assignment(917002)
  OR (SELECT available_until FROM fulfillment.captains WHERE person_id=917002) IS NOT NULL
 THEN RAISE EXCEPTION 'schedule failed to clear manual availability'; END IF;
 BEGIN
  UPDATE mobility.rides SET captain_person_id=917002,status='assigned',fare_minor=30000,fare_currency='YER' WHERE id=ride;
  RAISE EXCEPTION 'ride assigned outside shift';
 EXCEPTION WHEN serialization_failure THEN
  IF SQLERRM  IS DISTINCT FROM  'Captain is outside the active shift' THEN RAISE; END IF;
 END;
 IF fulfillment.transition_captain_shift('00000000-0000-4000-8000-000000917002',(shift->>'id')::bigint,1,'start')  IS DISTINCT FROM  '409'::jsonb THEN
  RAISE EXCEPTION 'future shift started'; END IF;
END;
$test$;
-- Exercise actual passenger offers before, during and after a configured shift.
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (917003),(917004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000917003',917003),('00000000-0000-4000-8000-000000917004',917004);
INSERT INTO fulfillment.captains(person_id,active,availability_revision) VALUES (917003,true,1);
SELECT public.prepare_test_captain(917003,'passenger');
INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
 VALUES (917010,'YE','Shift ride verification',true,1,917004);
INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
 VALUES (917011,917010,'Area',true,1,917004);
UPDATE fulfillment.vehicle_assignment_activation SET active=false WHERE id=1;
DO $test$
DECLARE
 op uuid:='00000000-0000-4000-8000-000000917001';
 captain uuid:='00000000-0000-4000-8000-000000917003';
 customer uuid:='00000000-0000-4000-8000-000000917004';
 shift jsonb; first_ride jsonb; second_ride jsonb; first_offer jsonb; second_offer jsonb; result jsonb;
 first_id bigint; second_id bigint; first_rev bigint; second_rev bigint;
BEGIN
 shift:=fulfillment.schedule_captain_shift(op,917003,clock_timestamp()-interval '1 minute',
  clock_timestamp()+interval '1 hour',NULL);
 IF shift->>'state' IS DISTINCT FROM 'scheduled' THEN RAISE EXCEPTION 'Shift scheduling failed: %',shift; END IF;
 first_ride:=mobility.request_ride(customer,917011,'A',917011,'B','economy',gen_random_uuid(),NULL,NULL,NULL,NULL,NULL,NULL);
 second_ride:=mobility.request_ride(customer,917011,'C',917011,'D','economy',gen_random_uuid(),NULL,NULL,NULL,NULL,NULL,NULL);
 first_id:=(first_ride->>'id')::bigint; first_rev:=(first_ride->>'revision')::bigint;
 second_id:=(second_ride->>'id')::bigint; second_rev:=(second_ride->>'revision')::bigint;
 IF mobility.submit_ride_offer(captain,first_id,first_rev,90000,NULL,NULL,NULL) IS DISTINCT FROM '403'::jsonb
 THEN RAISE EXCEPTION 'Offer before shift accepted'; END IF;
 shift:=fulfillment.transition_captain_shift(captain,(shift->>'id')::bigint,1,'start');
 IF shift->>'state' IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Shift did not start: %',shift; END IF;
 first_offer:=mobility.submit_ride_offer(captain,first_id,first_rev,90000,NULL,NULL,NULL);
 second_offer:=mobility.submit_ride_offer(captain,second_id,second_rev,90000,NULL,NULL,NULL);
 IF first_offer->>'id' IS NULL OR second_offer->>'id' IS NULL THEN RAISE EXCEPTION 'Active shift offer failed'; END IF;
 result:=mobility.select_ride_offer(customer,first_id,first_rev,(first_offer->>'id')::bigint);
 IF result->>'status' IS DISTINCT FROM 'assigned' THEN RAISE EXCEPTION 'Active shift selection failed: %',result; END IF;
 first_rev:=(result->>'revision')::bigint;
 shift:=fulfillment.transition_captain_shift(captain,(shift->>'id')::bigint,2,'complete');
 IF shift->>'state' IS DISTINCT FROM 'completed' OR mobility.select_ride_offer(customer,second_id,second_rev,(second_offer->>'id')::bigint) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Ended shift allowed a new assignment'; END IF;
 result:=mobility.captain_transition_ride_with_vehicle(captain,first_id,first_rev,'arrive',NULL,NULL,NULL);
 result:=mobility.captain_transition_ride_with_vehicle(captain,first_id,(result->>'revision')::bigint,'start',NULL,NULL,NULL);
 result:=mobility.captain_transition_ride_with_vehicle(captain,first_id,(result->>'revision')::bigint,'complete',NULL,NULL,NULL);
 IF result->>'status' IS DISTINCT FROM 'completed' OR (result->>'fareMinor')::bigint IS DISTINCT FROM 90000
 THEN RAISE EXCEPTION 'Previously assigned ride could not finish: %',result; END IF;
END;
$test$;
ROLLBACK;
