BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (918001),(918002),(918003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000918001',918001),
 ('00000000-0000-4000-8000-000000918002',918002),
 ('00000000-0000-4000-8000-000000918003',918003);
INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (918001,918001,'active');
INSERT INTO fulfillment.captains(person_id,active) VALUES (918002,true),(918003,true);
INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label) VALUES ('captain_test','Synthetic test');
INSERT INTO fulfillment.registered_vehicles(id,captain_person_id,vehicle_type,plate_number,make_model,color,
 verification_state,identity_namespace,identity_reference) OVERRIDING SYSTEM VALUE
 VALUES (918020,918002,'motorcycle','TEST918','Test','Black','verified','captain_test','TEST918');
INSERT INTO fulfillment.vehicle_registry_selections(captain_person_id,vehicle_id,revision) VALUES (918002,918020,1);
DO $test$
DECLARE result bigint;
BEGIN
 IF fulfillment.captain_service_allows(918002,'store') OR fulfillment.captain_service_allows(918002,'ride') THEN
  RAISE EXCEPTION 'Unclassified Captain must not receive work';
 END IF;
 IF operators.set_captain_service_state('00000000-0000-4000-8000-000000918002',918002,true,'delivery',false)<>-2 THEN
  RAISE EXCEPTION 'Non-operator changed service';
 END IF;
 IF operators.set_captain_service_state('00000000-0000-4000-8000-000000918001',918002,true,'delivery',false)<>918002 OR
    operators.set_captain_service_state('00000000-0000-4000-8000-000000918001',918003,true,'passenger',false)<>918003 THEN
  RAISE EXCEPTION 'Classification failed';
 END IF;
 IF NOT fulfillment.captain_service_allows(918002,'store') OR NOT fulfillment.captain_service_allows(918002,'parcel')
 OR NOT fulfillment.captain_service_allows(918002,'shopping') OR fulfillment.captain_service_allows(918002,'ride')
 OR NOT fulfillment.captain_service_allows(918003,'ride') OR fulfillment.captain_service_allows(918003,'store')
 OR fulfillment.captain_service_allows(918003,'parcel') OR fulfillment.captain_service_allows(918003,'shopping')
 OR fulfillment.captain_service_allows(918003,'unknown') THEN
  RAISE EXCEPTION 'Service isolation failed';
 END IF;
 BEGIN
  UPDATE fulfillment.captains SET requested_service='delivery',service_requested_at=clock_timestamp()
  WHERE person_id=918002;
  RAISE EXCEPTION 'Accepted a request for the current service';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 IF fulfillment.request_captain_service('00000000-0000-4000-8000-000000918002','passenger') IS DISTINCT FROM '{"service":"passenger"}'::jsonb OR
    fulfillment.request_captain_service('00000000-0000-4000-8000-000000918002','passenger') IS DISTINCT FROM '{"service":"passenger"}'::jsonb THEN
  RAISE EXCEPTION 'Request replay failed';
 END IF;
 IF (SELECT requested_service FROM fulfillment.captains WHERE person_id=918002) IS DISTINCT FROM 'passenger'
 OR NOT fulfillment.captain_service_allows(918002,'store') THEN RAISE EXCEPTION 'Request changed active service'; END IF;
 result:=operators.set_captain_service_state('00000000-0000-4000-8000-000000918001',918002,true,NULL,true);
 IF result<>918002 OR
    (SELECT requested_service FROM fulfillment.captains WHERE person_id=918002) IS NOT NULL THEN
  RAISE EXCEPTION 'Rejection failed';
 END IF;
 PERFORM fulfillment.request_captain_service('00000000-0000-4000-8000-000000918002','passenger');
 result:=operators.set_captain_service_state('00000000-0000-4000-8000-000000918001',918002,true,'passenger',false);
 IF result<>918002
 OR fulfillment.captain_service_allows(918002,'store') OR NOT fulfillment.captain_service_allows(918002,'ride')
 OR (SELECT requested_service FROM fulfillment.captains WHERE person_id=918002) IS NOT NULL THEN
  RAISE EXCEPTION 'Approval failed';
 END IF;
END;
$test$;

INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (918004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('00000000-0000-4000-8000-000000918004',918004);
INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
 VALUES (918010,'YE','Captain service test',true,1,918001);
INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
 VALUES (918011,918010,'Area',true,1,918001);
UPDATE fulfillment.vehicle_assignment_activation SET active=false WHERE id=1;
SELECT operators.set_captain_service_state('00000000-0000-4000-8000-000000918001',918002,true,'delivery',false);
UPDATE fulfillment.captains SET available_until=clock_timestamp()+interval '1 hour' WHERE person_id IN (918002,918003);
DO $test$
DECLARE ride jsonb; offer jsonb; result jsonb; ride_id bigint; revision bigint;
 customer uuid:='00000000-0000-4000-8000-000000918004';
 delivery uuid:='00000000-0000-4000-8000-000000918002';
 passenger uuid:='00000000-0000-4000-8000-000000918003';
BEGIN
 ride:=mobility.request_ride(customer,918011,'A',918011,'B','economy',gen_random_uuid(),NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 ride_id:=(ride->>'id')::bigint; revision:=(ride->>'revision')::bigint;
 IF mobility.submit_ride_offer(delivery,ride_id,revision,90000,NULL,NULL,NULL) IS DISTINCT FROM '403'::jsonb
 OR EXISTS (SELECT FROM jsonb_array_elements(mobility.captain_list_rides(delivery)) x WHERE (x->>'id')::bigint=ride_id) THEN
  RAISE EXCEPTION 'Delivery Captain received passenger work';
 END IF;
 offer:=mobility.submit_ride_offer(passenger,ride_id,revision,90000,NULL,NULL,NULL);
 IF offer->>'id' IS NULL THEN RAISE EXCEPTION 'Passenger offer failed: %',offer; END IF;
 PERFORM operators.set_captain_service_state('00000000-0000-4000-8000-000000918001',918003,true,'delivery',false);
 UPDATE fulfillment.captains SET available_until=clock_timestamp()+interval '1 hour' WHERE person_id=918003;
 result:=mobility.select_ride_offer(customer,ride_id,revision,(offer->>'id')::bigint);
 IF result IS DISTINCT FROM '409'::jsonb THEN RAISE EXCEPTION 'Stale offer accepted: %',result; END IF;
 PERFORM operators.set_captain_service_state('00000000-0000-4000-8000-000000918001',918003,true,'passenger',false);
 UPDATE fulfillment.captains SET available_until=clock_timestamp()+interval '1 hour' WHERE person_id=918003;
 result:=mobility.select_ride_offer(customer,ride_id,revision,(offer->>'id')::bigint);
 IF result->>'status' IS DISTINCT FROM 'assigned' THEN RAISE EXCEPTION 'Ride assignment failed: %',result; END IF;
 BEGIN
  PERFORM operators.set_captain_service_state('00000000-0000-4000-8000-000000918001',918003,true,'delivery',false);
  RAISE EXCEPTION 'Changed service during an active ride';
 EXCEPTION WHEN serialization_failure THEN
  IF SQLERRM<>'Captain service cannot change while work is active' THEN RAISE; END IF;
 END;
END;
$test$;

DO $test$
DECLARE receipt jsonb; key uuid:=gen_random_uuid();
BEGIN
 receipt:=fulfillment.submit_captain_join_with_service(key,'Test Captain','777000111','Sanaa','car',NULL,true,'passenger');
 IF receipt->>'id' IS NULL THEN RAISE EXCEPTION 'Join request failed: %',receipt; END IF;
 IF (SELECT requested_service FROM fulfillment.captain_join_requests WHERE request_id=key) IS DISTINCT FROM 'passenger'
 OR fulfillment.submit_captain_join_with_service(key,'Test Captain','777000111','Sanaa','motorcycle',NULL,true,'delivery') IS DISTINCT FROM '409'::jsonb THEN
  RAISE EXCEPTION 'Join service replay mismatch';
 END IF;
 IF fulfillment.submit_captain_join_with_service(key,'Test Captain','777000111','Sanaa','car',NULL,true,'passenger')->>'id' IS DISTINCT FROM receipt->>'id' THEN
  RAISE EXCEPTION 'Join replay failed';
 END IF;
END;
$test$;
ROLLBACK;
