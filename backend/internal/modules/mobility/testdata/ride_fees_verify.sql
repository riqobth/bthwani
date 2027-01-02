BEGIN;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000938002';
 captain uuid:='00000000-0000-4000-8000-000000938003';
 other uuid:='00000000-0000-4000-8000-000000938004';
 ride jsonb; offer jsonb; result jsonb; rid bigint; rev bigint; entries bigint;
BEGIN
 INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES(938001),(938002),(938003),(938004);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(customer,938002),(captain,938003),(other,938004);
 INSERT INTO fulfillment.captains(person_id,active,availability_revision,available_until,service)
  VALUES(938003,true,1,clock_timestamp()+interval '10 minutes','passenger');
 INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
  VALUES(938010,'YE','Ride fee verification',true,1,938001);
 INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
  VALUES(938011,938010,'Area',true,1,938001);
 IF mobility.estimate_ride_fare_route(15,44,15.01,44.01,NULL,NULL,'economy')->>'disclaimer'
  NOT LIKE '%لا تُضاف رسوم انتظار تلقائية%' THEN RAISE EXCEPTION 'Waiting disclosure missing'; END IF;
 UPDATE fulfillment.vehicle_assignment_activation SET active=false WHERE id=1;
 SELECT count(*) INTO entries FROM finance.journal_entries;
 ride:=mobility.request_ride(customer,938011,'A',938011,'B','economy',gen_random_uuid(),NULL,NULL,NULL,NULL,NULL,NULL);
 rid:=(ride->>'id')::bigint; rev:=(ride->>'revision')::bigint;
 offer:=mobility.submit_ride_offer(captain,rid,rev,90000,NULL,NULL,NULL);
 result:=mobility.select_ride_offer(customer,rid,rev,(offer->>'id')::bigint);
 rev:=(result->>'revision')::bigint;
 IF mobility.cancel_customer_ride(other,rid,rev) IS NOT NULL THEN RAISE EXCEPTION 'Foreign cancellation'; END IF;
 result:=mobility.cancel_customer_ride(customer,rid,rev);
 IF result->>'status' IS DISTINCT FROM 'cancelled' OR (result->>'fareMinor')::bigint IS DISTINCT FROM 90000 OR
  (SELECT count(*) FROM finance.journal_entries) IS DISTINCT FROM entries THEN RAISE EXCEPTION 'Cancellation altered financial commitment: %',result; END IF;
 ride:=mobility.request_ride(customer,938011,'A',938011,'B','economy',gen_random_uuid(),NULL,NULL,NULL,NULL,NULL,NULL);
 rid:=(ride->>'id')::bigint; rev:=(ride->>'revision')::bigint;
 offer:=mobility.submit_ride_offer(captain,rid,rev,90000,NULL,NULL,NULL);
 result:=mobility.select_ride_offer(customer,rid,rev,(offer->>'id')::bigint);
 rev:=(result->>'revision')::bigint;
 result:=mobility.captain_transition_ride_with_vehicle(captain,rid,rev,'arrive',NULL,NULL,NULL);
 rev:=(result->>'revision')::bigint;
 -- Simulate a long wait without changing the accepted fare.
 UPDATE mobility.rides SET updated_at=clock_timestamp()-interval '2 hours' WHERE id=rid;
 result:=mobility.captain_transition_ride_with_vehicle(captain,rid,rev,'start',NULL,NULL,NULL);
 rev:=(result->>'revision')::bigint;
 result:=mobility.captain_transition_ride_with_vehicle(captain,rid,rev,'complete',NULL,NULL,NULL);
 IF result->>'status' IS DISTINCT FROM 'completed' OR (result->>'fareMinor')::bigint IS DISTINCT FROM 90000 OR
  (SELECT count(*) FROM finance.journal_entries) IS DISTINCT FROM entries THEN RAISE EXCEPTION 'Waiting altered financial commitment: %',result; END IF;
END $test$;
ROLLBACK;
