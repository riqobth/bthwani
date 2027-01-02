-- Exercise the owning offer operations in a disposable database.
BEGIN;
DO $$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000920001';
 captain uuid:='00000000-0000-4000-8000-000000920002';
 other uuid:='00000000-0000-4000-8000-000000920003';
 ride jsonb; offer jsonb; second jsonb; result jsonb; page jsonb; estimate jsonb; candidate jsonb; rid bigint; rev bigint;
BEGIN
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES(920001),(920002),(920003);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(customer,920001),(captain,920002),(other,920003);
 INSERT INTO fulfillment.captains(person_id,active,availability_revision,available_until)
  VALUES(920002,true,1,clock_timestamp()+interval '10 minutes'),(920003,true,1,clock_timestamp()+interval '10 minutes');
 PERFORM public.prepare_test_captain(920002,'passenger');
 PERFORM public.prepare_test_captain(920003,'passenger');
 INSERT INTO geography.cities(id,country_code,name,active,created_by) VALUES(920010,'YE','Test city',true,920001);
 INSERT INTO geography.service_areas(id,city_id,name,active,created_by) VALUES(920011,920010,'Test area',true,920001),(920012,920010,'Stop area',true,920001);
 UPDATE fulfillment.vehicle_assignment_activation SET active=false WHERE id=1;
 PERFORM set_config('session_replication_role','origin',true);
 ride:=mobility.request_ride(customer,920011,'A',920011,'B','economy','00000000-0000-4000-8000-000000920011',NULL,NULL,NULL,NULL,NULL,NULL);
 rid:=(ride->>'id')::bigint; rev:=(ride->>'revision')::bigint;
 IF mobility.submit_ride_offer(customer,rid,rev,30000,NULL,NULL,NULL)<>'403'::jsonb THEN
  RAISE EXCEPTION 'Customer submitted a Captain offer'; END IF;
 IF mobility.submit_ride_offer(captain,rid,rev,160001,NULL,NULL,NULL)<>'400'::jsonb THEN
  RAISE EXCEPTION 'Offer exceeded the disclosed ceiling'; END IF;
 offer:=mobility.submit_ride_offer(captain,rid,rev,30000,NULL,NULL,NULL);
 second:=mobility.submit_ride_offer(other,rid,rev,40000,NULL,NULL,NULL);
 IF offer->>'id' IS NULL OR second->>'id' IS NULL OR
  mobility.submit_ride_offer(captain,rid,rev,30000,NULL,NULL,NULL)<>offer OR
  mobility.submit_ride_offer(captain,rid,rev,31000,NULL,NULL,NULL)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Offer replay failed: %, %',offer,second; END IF;
 IF mobility.customer_ride_offers(other,rid) IS NOT NULL THEN RAISE EXCEPTION 'Foreign offers exposed'; END IF;
 page:=mobility.customer_ride_offers_with_basis(customer,rid);
 IF mobility.customer_ride_offers_with_basis(other,rid) IS NOT NULL OR
  page->'offers'->0->'offer' IS DISTINCT FROM offer OR
  page->'offers'->0->>'minimumFareMinor' IS DISTINCT FROM '80000' OR
  page->'offers'->0 ? 'estimate' THEN RAISE EXCEPTION 'Missing-pin basis or authorization failed'; END IF;
 -- A pre-migration offer has no recorded basis. It cannot be selected.
 UPDATE mobility.ride_fare_offers SET basis_minimum_minor=NULL WHERE id=(second->>'id')::bigint;
 IF mobility.select_ride_offer(customer,rid,rev,(second->>'id')::bigint)<>'409'::jsonb THEN
  RAISE EXCEPTION 'An offer without a recorded basis was selected'; END IF;
 result:=mobility.select_ride_offer(customer,rid,rev,(offer->>'id')::bigint);
 IF result->>'status'<>'assigned' OR (result->>'fareMinor')::bigint<>30000 OR
  (result->>'captainPersonId')::bigint<>920002 THEN RAISE EXCEPTION 'Selection failed: %',result; END IF;
 IF mobility.select_ride_offer(customer,rid,rev,(offer->>'id')::bigint)->>'id'<>rid::text OR
  mobility.select_ride_offer(customer,rid,rev,(second->>'id')::bigint)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Competing selection or replay failed'; END IF;
 ride:=mobility.request_ride(customer,920011,'A',920011,'B','economy','00000000-0000-4000-8000-000000920012',NULL,NULL,NULL,NULL,NULL,NULL);
 rid:=(ride->>'id')::bigint; rev:=(ride->>'revision')::bigint;
 result:=mobility.set_ride_auto_ceiling(customer,rid,rev,35000);
 rev:=(result->>'revision')::bigint;
 offer:=mobility.submit_ride_offer(captain,rid,rev,30000,NULL,NULL,NULL);
 IF offer->>'selected'<>'true' OR (SELECT status FROM mobility.rides WHERE id=rid)<>'assigned' THEN
  RAISE EXCEPTION 'Opt-in auto selection failed: %',offer; END IF;
 ride:=mobility.request_ride(customer,920011,'A',920011,'B','economy',
  '00000000-0000-4000-8000-000000920014',NULL,15,44,NULL,15.01,44.01,920012,'StopPrivate',NULL,15.005,44.02);
 rid:=(ride->>'id')::bigint; rev:=(ride->>'revision')::bigint;
 SELECT value INTO candidate FROM jsonb_array_elements(mobility.captain_list_rides(captain)) WHERE (value->>'id')::bigint=rid;
 IF candidate IS NULL OR candidate ? 'intermediateStop' OR candidate::text LIKE '%StopPrivate%' THEN
  RAISE EXCEPTION 'Unassigned Captain received private stop or no candidate: %',candidate; END IF;
 IF (candidate->>'intermediateAreaId')::bigint IS DISTINCT FROM 920012 OR
  candidate->>'intermediateAreaName' IS NULL THEN
  RAISE EXCEPTION 'Unassigned Captain lacks the stop area summary: %',candidate; END IF;
 UPDATE geography.service_areas SET active=false,revision=revision+1 WHERE id=920012;
 IF mobility.submit_ride_offer(captain,rid,rev,30000,NULL,NULL,NULL)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Inactive stop accepted an offer'; END IF;
 UPDATE geography.service_areas SET active=true,revision=revision+1 WHERE id=920012;
 offer:=mobility.submit_ride_offer(captain,rid,rev,30000,NULL,NULL,NULL);
 estimate:=mobility.estimate_ride_fare_route(15,44,15.01,44.01,15.005,44.02,'economy');
 page:=mobility.customer_ride_offers_with_basis(customer,rid);
 IF page->'offers'->0->'estimate' IS DISTINCT FROM estimate OR
  page->'offers'->0->'offer' IS DISTINCT FROM offer OR
  page->'offers'->0 ? 'minimumFareMinor' OR
  mobility.submit_ride_offer(captain,rid,rev,30000,NULL,NULL,NULL) IS DISTINCT FROM offer OR
  mobility.customer_ride_offers_with_basis(customer,rid)->'offers'->0->'estimate' IS DISTINCT FROM estimate THEN
  RAISE EXCEPTION 'Route basis or replay failed'; END IF;
 UPDATE geography.service_areas SET active=false,revision=revision+1 WHERE id=920012;
 BEGIN
  PERFORM mobility.select_ride_offer(customer,rid,rev,(offer->>'id')::bigint);
  RAISE EXCEPTION 'Inactive stop was assigned';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 IF (SELECT selected_at IS NOT NULL FROM mobility.ride_fare_offers WHERE id=(offer->>'id')::bigint) THEN
  RAISE EXCEPTION 'Failed assignment retained offer selection'; END IF;
 UPDATE geography.service_areas SET active=true,revision=revision+1 WHERE id=920012;
 result:=mobility.select_ride_offer(customer,rid,rev,(offer->>'id')::bigint);
 IF result->'intermediateStop'->>'address' IS DISTINCT FROM 'StopPrivate' OR
  mobility.get_ride_submission(customer,'00000000-0000-4000-8000-000000920014')->'intermediateStop'->>'address' IS DISTINCT FROM 'StopPrivate' OR
  NOT EXISTS (SELECT FROM jsonb_array_elements(mobility.captain_list_rides(captain)) x WHERE (x->>'id')::bigint=rid AND x->'intermediateStop'->>'address'='StopPrivate') OR
  NOT EXISTS (SELECT FROM jsonb_array_elements(mobility.operator_list_rides()) x WHERE (x->>'id')::bigint=rid AND x->'intermediateStop'->>'address'='StopPrivate') THEN
  RAISE EXCEPTION 'Accepted route missing from authorized readbacks: %',result; END IF;
 ride:=mobility.request_ride(customer,920011,'A',920011,'B','economy','00000000-0000-4000-8000-000000920013',NULL,NULL,NULL,NULL,NULL,NULL);
 rid:=(ride->>'id')::bigint; rev:=(ride->>'revision')::bigint;
 result:=mobility.set_ride_auto_ceiling(customer,rid,rev,35000); rev:=(result->>'revision')::bigint;
 result:=mobility.set_ride_auto_ceiling(customer,rid,rev,NULL); rev:=(result->>'revision')::bigint;
 offer:=mobility.submit_ride_offer(captain,rid,rev,30000,NULL,NULL,NULL);
 IF offer->>'selected'<>'false' THEN RAISE EXCEPTION 'Disabled auto selection occurred'; END IF;
 UPDATE mobility.ride_fare_offers SET expires_at=clock_timestamp()-interval '1 second' WHERE id=(offer->>'id')::bigint;
 IF mobility.select_ride_offer(customer,rid,rev,(offer->>'id')::bigint)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Expired offer selected'; END IF;
 BEGIN
  UPDATE mobility.rides SET fare_minor=100,fare_currency='YER' WHERE id=rid;
  RAISE EXCEPTION 'Legacy fare write accepted';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
END $$;
ROLLBACK;

BEGIN;
DO $test$
DECLARE customer uuid:=gen_random_uuid(); captain uuid; captains uuid[]:=ARRAY[]::uuid[];
 ride jsonb; offer jsonb; first_offer bigint; rid bigint; rev bigint; n integer;
BEGIN
 INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE SELECT x FROM generate_series(939001,939007) AS x;
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(customer,939001);
 INSERT INTO fulfillment.captains(person_id,active,availability_revision,available_until)
  SELECT x,true,1,clock_timestamp()+interval '10 minutes' FROM generate_series(939002,939007) AS x;
 PERFORM public.prepare_test_captain(x,'passenger') FROM generate_series(939002,939007) x;
 FOR n IN 939002..939007 LOOP
  captain:=gen_random_uuid(); captains:=array_append(captains,captain);
  INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(captain,n);
 END LOOP;
 INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
  VALUES(939010,'YE','Offer limits',true,1,939001);
 INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
  VALUES(939011,939010,'Area',true,1,939001);
 UPDATE fulfillment.vehicle_assignment_activation SET active=false WHERE id=1;
 ride:=mobility.request_ride(customer,939011,'A',939011,'B','economy',gen_random_uuid(),NULL,NULL,NULL,NULL,NULL,NULL);
 rid:=(ride->>'id')::bigint; rev:=(ride->>'revision')::bigint;
 FOR n IN 1..5 LOOP
  offer:=mobility.submit_ride_offer(captains[n],rid,rev,90000,NULL,NULL,NULL);
  IF offer->>'id' IS NULL OR (offer->>'ceilingMinor')::bigint<>160000 OR
   (offer->>'expiresAt')::timestamptz>clock_timestamp()+interval '2 minutes' OR
   (offer->>'expiresAt')::timestamptz<clock_timestamp()+interval '1 minute'
  THEN RAISE EXCEPTION 'Invalid bounded offer: %',offer; END IF;
  IF n=1 THEN first_offer:=(offer->>'id')::bigint; END IF;
  IF mobility.submit_ride_offer(captains[n],rid,rev,90000,NULL,NULL,NULL)<>offer
   THEN RAISE EXCEPTION 'Offer replay changed'; END IF;
 END LOOP;
 IF mobility.submit_ride_offer(captains[6],rid,rev,90000,NULL,NULL,NULL)<>'409'::jsonb OR
  (SELECT count(*) FROM mobility.ride_fare_offers WHERE ride_id=rid)<>5
 THEN RAISE EXCEPTION 'Offer count exceeded'; END IF;
 UPDATE mobility.ride_fare_offers SET expires_at=clock_timestamp()-interval '1 second' WHERE id=first_offer;
 IF mobility.select_ride_offer(customer,rid,rev,first_offer)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Expired offer accepted'; END IF;
END $test$;
ROLLBACK;
