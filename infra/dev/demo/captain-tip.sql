-- Explicit synthetic scenario. Complete through the owning operations in one transaction.
DO $$
DECLARE
 customer uuid; captain uuid; passenger_captain uuid; merchant uuid; operator_subject uuid;
 shop bigint; purchase bigint; area bigint; rev bigint; availability bigint; ride jsonb; ride_id bigint; proof text; offer jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=7102;
 SELECT provider_subject INTO STRICT passenger_captain FROM identity.identity_links WHERE person_id=971103;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT l.provider_subject INTO STRICT operator_subject FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT s.store_id INTO STRICT shop FROM merchants.store_drafts s WHERE s.original_name='مخبز التجربة';
 SELECT id INTO STRICT purchase FROM commerce.orders WHERE store_id=shop AND customer_person_id=7101 ORDER BY id LIMIT 1;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
 -- The fixed request identifies this scenario even when the ride has since changed.
 SELECT id INTO ride_id FROM mobility.rides WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d004';
 IF ride_id IS NOT NULL AND EXISTS(SELECT FROM commerce.orders WHERE id=purchase AND status='completed') THEN RETURN; END IF;
 SELECT availability_revision INTO STRICT availability FROM fulfillment.captains WHERE person_id=7102;
 IF (SELECT available_until IS NULL OR available_until<=clock_timestamp() FROM fulfillment.captains WHERE person_id=7102) THEN
  IF fulfillment.set_availability(captain,availability,240)<0 THEN RAISE EXCEPTION 'Synthetic Captain is outside an active shift'; END IF;
 END IF;
 SELECT revision INTO STRICT rev FROM commerce.orders WHERE id=purchase;
 IF (SELECT status FROM commerce.orders WHERE id=purchase)='ready' THEN
  rev:=fulfillment.act(customer,purchase,rev,'request',NULL);
  IF rev<1 THEN RAISE EXCEPTION 'Synthetic delivery request failed'; END IF;
  rev:=fulfillment.act(captain,purchase,rev,'claim',NULL);
  IF rev<1 THEN RAISE EXCEPTION 'Synthetic delivery claim failed'; END IF;
  rev:=fulfillment.transition(merchant,purchase,rev,'authorize',shop);
  IF rev<1 THEN RAISE EXCEPTION 'Synthetic delivery authorization failed'; END IF;
  rev:=fulfillment.act(captain,purchase,rev,'pickup',NULL);
  IF rev<1 THEN RAISE EXCEPTION 'Synthetic delivery pickup failed'; END IF;
  SELECT handoff_code INTO STRICT proof FROM fulfillment.deliveries WHERE order_id=purchase;
  rev:=fulfillment.act(customer,purchase,rev,'receive',proof);
  IF rev<1 THEN RAISE EXCEPTION 'Synthetic delivery receipt failed'; END IF;
 ELSIF (SELECT status FROM commerce.orders WHERE id=purchase)<>'completed' THEN
  RAISE EXCEPTION 'Synthetic delivery was changed; use a fresh isolated profile';
 END IF;
 IF ride_id IS NULL THEN
  SELECT availability_revision INTO STRICT availability FROM fulfillment.captains WHERE person_id=971103;
  IF (SELECT available_until IS NULL OR available_until<=clock_timestamp() FROM fulfillment.captains WHERE person_id=971103) THEN
   IF fulfillment.set_availability(passenger_captain,availability,240)<0 THEN RAISE EXCEPTION 'Synthetic passenger Captain unavailable'; END IF;
  END IF;
  ride:=mobility.request_ride(customer,area,'نقطة التجربة',area,'وجهة التجربة','economy',
   '00000000-0000-4000-8000-00000000d004',NULL,NULL,NULL,NULL,NULL,NULL);
  ride_id:=(ride->>'id')::bigint;
  SELECT mobility.submit_ride_offer(passenger_captain,ride_id,(ride->>'revision')::bigint,30000,
   (SELECT s.vehicle_id FROM fulfillment.vehicle_registry_selections s JOIN fulfillment.vehicle_assignment_activation g ON g.id=1 AND g.active WHERE s.captain_person_id=971103),
   (SELECT s.revision FROM fulfillment.vehicle_registry_selections s JOIN fulfillment.vehicle_assignment_activation g ON g.id=1 AND g.active WHERE s.captain_person_id=971103),
   (SELECT v.identity_revision FROM fulfillment.vehicle_registry_selections s JOIN fulfillment.registered_vehicles v ON v.id=s.vehicle_id
    JOIN fulfillment.vehicle_assignment_activation g ON g.id=1 AND g.active WHERE s.captain_person_id=971103)) INTO offer;
  IF offer->>'id' IS NULL THEN RAISE EXCEPTION 'Synthetic Captain offer failed: %',offer; END IF;
  ride:=mobility.select_ride_offer(customer,ride_id,(ride->>'revision')::bigint,(offer->>'id')::bigint);
  ride:=mobility.captain_transition_ride(passenger_captain,ride_id,(ride->>'revision')::bigint,'arrive');
  ride:=mobility.captain_transition_ride(passenger_captain,ride_id,(ride->>'revision')::bigint,'start');
  ride:=mobility.captain_transition_ride(passenger_captain,ride_id,(ride->>'revision')::bigint,'complete');
  IF ride->>'status' IS DISTINCT FROM 'completed' THEN RAISE EXCEPTION 'Synthetic ride completion failed'; END IF;
 END IF;
END;
$$;
