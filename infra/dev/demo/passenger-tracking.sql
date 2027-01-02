-- Prepare an active synthetic passenger ride using the owning operations.
DO $$
DECLARE customer uuid; captain uuid; operator_subject uuid; area bigint; availability bigint;
 shift jsonb; ride jsonb; offer jsonb; ride_id bigint;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=971103;
 SELECT l.provider_subject INTO STRICT operator_subject FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
 IF EXISTS(SELECT FROM mobility.rides WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d082') THEN RETURN; END IF;
 IF NOT fulfillment.captain_shift_allows_assignment(971103) THEN
  shift:=fulfillment.schedule_captain_shift(operator_subject,971103,clock_timestamp()-interval '1 hour',
   clock_timestamp()+interval '8 hours','مناوبة تتبع الرحلة التجريبية');
  IF shift->>'state' IS DISTINCT FROM 'scheduled' THEN RAISE EXCEPTION 'Synthetic shift scheduling failed'; END IF;
  shift:=fulfillment.transition_captain_shift(captain,(shift->>'id')::bigint,1,'start');
  IF shift->>'state' IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Synthetic shift start failed'; END IF;
 END IF;
 SELECT availability_revision INTO STRICT availability FROM fulfillment.captains WHERE person_id=971103;
 IF (SELECT available_until IS NULL OR available_until<=clock_timestamp() FROM fulfillment.captains WHERE person_id=971103) THEN
  IF fulfillment.set_availability(captain,availability,240)<0 THEN RAISE EXCEPTION 'Synthetic Captain unavailable'; END IF;
 END IF;
 ride:=mobility.request_ride(customer,area,'نقطة انطلاق التتبع',area,'وجهة التتبع','economy',
  '00000000-0000-4000-8000-00000000d082',NULL,NULL,NULL,NULL,NULL,NULL);
 ride_id:=(ride->>'id')::bigint;
 SELECT mobility.submit_ride_offer(captain,ride_id,(ride->>'revision')::bigint,30000,
  (SELECT s.vehicle_id FROM fulfillment.vehicle_registry_selections s JOIN fulfillment.vehicle_assignment_activation g ON g.id=1 AND g.active WHERE s.captain_person_id=971103),
  (SELECT s.revision FROM fulfillment.vehicle_registry_selections s JOIN fulfillment.vehicle_assignment_activation g ON g.id=1 AND g.active WHERE s.captain_person_id=971103),
  (SELECT v.identity_revision FROM fulfillment.vehicle_registry_selections s JOIN fulfillment.registered_vehicles v ON v.id=s.vehicle_id
   JOIN fulfillment.vehicle_assignment_activation g ON g.id=1 AND g.active WHERE s.captain_person_id=971103)) INTO offer;
 IF offer->>'id' IS NULL THEN RAISE EXCEPTION 'Synthetic Captain offer failed'; END IF;
 ride:=mobility.select_ride_offer(customer,ride_id,(ride->>'revision')::bigint,(offer->>'id')::bigint);
 ride:=mobility.captain_transition_ride(captain,ride_id,(ride->>'revision')::bigint,'arrive');
 ride:=mobility.captain_transition_ride(captain,ride_id,(ride->>'revision')::bigint,'start');
 IF ride->>'status' IS DISTINCT FROM 'in_progress' THEN RAISE EXCEPTION 'Synthetic ride start failed'; END IF;
END;
$$;
