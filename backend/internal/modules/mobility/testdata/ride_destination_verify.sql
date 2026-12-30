BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (936001),(936002),(936003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000936002',936002),('00000000-0000-4000-8000-000000936003',936003);
INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (936003,936003,'active');
INSERT INTO fulfillment.captains(person_id,active,availability_revision) VALUES (936003,true,1);
INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
 VALUES (936010,'YE','Destination verification',true,1,936001);
INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
 VALUES (936011,936010,'Area',true,1,936001);
DO $test$
DECLARE r mobility.rides; passenger uuid; captain uuid; other uuid:=gen_random_uuid();
 change uuid:=gen_random_uuid(); proposal uuid:=gen_random_uuid(); decision uuid:=gen_random_uuid();
 result jsonb; initial jsonb; rev bigint; cap bigint; area bigint; lat double precision; lng double precision;
BEGIN
 passenger:='00000000-0000-4000-8000-000000936002';
 captain:='00000000-0000-4000-8000-000000936003'; cap:=936003;
 result:=mobility.request_ride(passenger,936011,'Pickup',936011,'Original destination','economy',
  '00000000-0000-4000-8000-000000936004',NULL,15,44,NULL,15.01,44.01,936011,'Stop',NULL,15.005,44.005);
 SELECT * INTO STRICT r FROM mobility.rides WHERE id=(result->>'id')::bigint;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE mobility.rides SET status='in_progress',captain_person_id=cap,fare_minor=90000,fare_currency='YER',
  fare_approved_revision=revision WHERE id=r.id RETURNING * INTO r;
 PERFORM set_config('session_replication_role','origin',true);
 IF mobility.change_ride_destination(passenger,r.id,gen_random_uuid(),'request',NULL,r.revision,
  r.dropoff_area_id,'Unproven payer',NULL,15.02,44.02,NULL) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Unproven original fare accepted'; END IF;
 INSERT INTO mobility.ride_fare_offers(ride_id,captain_id,amount_minor,ceiling_minor,currency,expires_at,selected_at)
 VALUES(r.id,cap,90000,100000,'YER',clock_timestamp()+interval '2 minutes',clock_timestamp());
 rev:=r.revision; area:=r.dropoff_area_id; lat:=r.dropoff_latitude; lng:=r.dropoff_longitude;
 IF lat IS NULL OR lng IS NULL THEN RAISE EXCEPTION 'Missing synthetic coordinates'; END IF;
 IF mobility.read_destination_change(other,r.id,NULL) IS DISTINCT FROM '404'::jsonb OR
  mobility.change_ride_destination(other,r.id,change,'request',NULL,rev,area,'New destination',NULL,lat+0.001,lng,NULL) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Unauthorized request'; END IF;
 result:=mobility.change_ride_tracking_route(passenger,r.id,0,repeat('a',64),rev,r.pickup_address,r.dropoff_address,r.intermediate_address);
 IF result->>'active' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Tracking setup failed: %',result; END IF;
 initial:=mobility.change_ride_destination(passenger,r.id,change,'request',NULL,rev,area,'New destination',NULL,lat+0.001,lng,NULL);
 IF (SELECT mobility.ride_json(m)->'destinationChange'->>'id' FROM mobility.rides m WHERE m.id=r.id) IS DISTINCT FROM change::text OR
  initial->>'state' IS DISTINCT FROM 'requested' OR
  mobility.change_ride_destination(passenger,r.id,change,'request',NULL,rev,area,'New destination',NULL,lat+0.001,lng,NULL) IS DISTINCT FROM initial OR
  mobility.change_ride_destination(passenger,r.id,change,'request',NULL,rev,area,'Different',NULL,lat+0.001,lng,NULL) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Request replay failed: %',initial; END IF;
 IF mobility.change_ride_destination(passenger,r.id,change,'propose',proposal,rev,NULL,NULL,NULL,NULL,NULL,80000) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Passenger proposed'; END IF;
 result:=mobility.change_ride_destination(captain,r.id,change,'propose',proposal,rev,NULL,NULL,NULL,NULL,NULL,80000);
 IF result->>'state' IS DISTINCT FROM 'proposed' OR
  mobility.change_ride_destination(captain,r.id,change,'propose',proposal,rev,NULL,NULL,NULL,NULL,NULL,80001) IS DISTINCT FROM '409'::jsonb THEN RAISE EXCEPTION 'Proposal failed: %',result; END IF;
 IF mobility.change_ride_destination(captain,r.id,change,'accept',decision,rev,NULL,NULL,NULL,NULL,NULL,NULL) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Captain accepted'; END IF;
 BEGIN
  UPDATE mobility.rides SET dropoff_address='Forged',revision=revision+1 WHERE id=r.id;
  RAISE EXCEPTION 'Forged route allowed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 result:=mobility.change_ride_destination(passenger,r.id,change,'accept',decision,rev,NULL,NULL,NULL,NULL,NULL,NULL);
 IF mobility.read_destination_change(captain,r.id,change) IS DISTINCT FROM '404'::jsonb OR
  (SELECT mobility.ride_json(m)->'destinationChange' FROM mobility.rides m WHERE m.id=r.id) IS NOT NULL
 THEN RAISE EXCEPTION 'Historical destination disclosed'; END IF;
 IF mobility.public_ride_tracking(repeat('a',64)) IS DISTINCT FROM '404'::jsonb THEN RAISE EXCEPTION 'Old sharing remained active'; END IF;
 IF result->>'state' IS DISTINCT FROM 'accepted' OR NOT EXISTS(SELECT FROM mobility.rides WHERE id=r.id AND dropoff_address='New destination'
  AND fare_minor=80000 AND revision=rev+1) OR
  mobility.change_ride_destination(passenger,r.id,change,'accept',decision,rev,NULL,NULL,NULL,NULL,NULL,NULL) IS DISTINCT FROM result
 THEN RAISE EXCEPTION 'Acceptance failed: %',result; END IF;
 IF (mobility.request_ride(passenger,936011,'Pickup',936011,'Original destination','economy',
  '00000000-0000-4000-8000-000000936004',NULL,15,44,NULL,15.01,44.01,936011,'Stop',NULL,15.005,44.005)->>'id')::bigint
  IS DISTINCT FROM r.id THEN RAISE EXCEPTION 'Original submission did not recover after destination change'; END IF;
 BEGIN
  PERFORM mobility.request_ride(passenger,936011,'Pickup',936011,'New destination','economy',
   '00000000-0000-4000-8000-000000936004',NULL,15,44,NULL,lat,lng,936011,'Stop',NULL,15.005,44.005);
  RAISE EXCEPTION 'Amended destination accepted as original request';
 EXCEPTION WHEN unique_violation THEN NULL; END;

 IF (mobility.request_ride(passenger,936011,'Pickup',936011,'Original destination','economy',
  '00000000-0000-4000-8000-000000936004',NULL,15,44,NULL,15.01,44.01,936011,'Stop',NULL,15.005,44.005)->>'id')::bigint
  IS DISTINCT FROM r.id THEN RAISE EXCEPTION 'Original submission did not recover after destination change'; END IF;
 BEGIN
  PERFORM mobility.request_ride(passenger,936011,'Pickup',936011,'New destination','economy',
   '00000000-0000-4000-8000-000000936004',NULL,15,44,NULL,lat,lng,936011,'Stop',NULL,15.005,44.005);
  RAISE EXCEPTION 'Amended destination accepted as original request';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  UPDATE mobility.rides SET fare_minor=90000,fare_approved_revision=revision+1,revision=revision+1 WHERE id=r.id;
  RAISE EXCEPTION 'Forged fare allowed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 change:=gen_random_uuid(); decision:=gen_random_uuid(); rev:=rev+1;
 result:=mobility.change_ride_destination(passenger,r.id,change,'request',NULL,rev,area,'Unsafe destination',NULL,lat+0.002,lng,NULL);
 IF result->>'state' IS DISTINCT FROM 'requested' THEN RAISE EXCEPTION 'Second request failed: %',result; END IF;
 result:=mobility.change_ride_destination(passenger,r.id,change,'support',decision,rev,NULL,NULL,NULL,NULL,NULL,NULL);
 IF result->>'state' IS DISTINCT FROM 'support' OR result->>'supportCaseId' IS NULL OR
  mobility.change_ride_destination(passenger,r.id,change,'support',decision,rev,NULL,NULL,NULL,NULL,NULL,NULL) IS DISTINCT FROM result
 THEN RAISE EXCEPTION 'Support handoff failed: %',result; END IF;
 change:=gen_random_uuid(); decision:=gen_random_uuid();
 result:=mobility.change_ride_destination(passenger,r.id,change,'request',NULL,rev,area,'Declined destination',NULL,lat+0.003,lng,NULL);
 IF result->>'state' IS DISTINCT FROM 'requested' THEN RAISE EXCEPTION 'Third request failed'; END IF;
 result:=mobility.change_ride_destination(passenger,r.id,change,'decline',decision,rev,NULL,NULL,NULL,NULL,NULL,NULL);
 IF result->>'state' IS DISTINCT FROM 'declined' OR NOT EXISTS(SELECT FROM mobility.rides WHERE id=r.id AND revision=rev AND dropoff_address='New destination')
 THEN RAISE EXCEPTION 'Decline changed the original agreement'; END IF;
 change:=gen_random_uuid();
 result:=mobility.change_ride_destination(passenger,r.id,change,'request',NULL,rev,area,'Expired destination',NULL,lat+0.004,lng,NULL);
 UPDATE fulfillment.captains SET active=false WHERE person_id=cap;
 IF mobility.read_destination_change(captain,r.id,change) IS DISTINCT FROM '404'::jsonb OR
  mobility.change_ride_destination(captain,r.id,change,'propose',gen_random_uuid(),rev,NULL,NULL,NULL,NULL,NULL,80000) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Revoked captain retained access'; END IF;
 UPDATE fulfillment.captains SET active=true WHERE person_id=cap;
 UPDATE mobility.ride_destination_changes SET expires_at=clock_timestamp()-interval '1 second' WHERE id=change;
 IF mobility.read_destination_change(captain,r.id,change) IS DISTINCT FROM '404'::jsonb OR
  (SELECT mobility.ride_json(m)->'destinationChange' FROM mobility.rides m WHERE m.id=r.id) IS NOT NULL
 THEN RAISE EXCEPTION 'Expired destination disclosed'; END IF;
 IF mobility.read_destination_change(passenger,r.id,change)->>'state' IS DISTINCT FROM 'expired' OR
  mobility.change_ride_destination(captain,r.id,change,'propose',gen_random_uuid(),rev,NULL,NULL,NULL,NULL,NULL,80000) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Expired proposal accepted'; END IF;
 IF has_table_privilege('scope_runtime','mobility.ride_destination_changes','INSERT,UPDATE,DELETE') THEN
  RAISE EXCEPTION 'Runtime can forge amendment evidence'; END IF;

END;
$test$;

ROLLBACK;
