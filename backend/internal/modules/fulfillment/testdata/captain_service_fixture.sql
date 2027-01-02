-- Test database only. Explicitly prepare the service and vehicle for assignment fixtures.
CREATE FUNCTION public.prepare_test_captain(captain bigint, service text) RETURNS void
 LANGUAGE plpgsql AS $$
DECLARE vehicle bigint;
BEGIN
 UPDATE fulfillment.captains SET service=prepare_test_captain.service WHERE person_id=captain;
 IF service='delivery' THEN
  INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label)
   VALUES ('test_captain_fixture','Test fixture') ON CONFLICT DO NOTHING;
  INSERT INTO fulfillment.registered_vehicles(captain_person_id,vehicle_type,plate_number,make_model,color,
   verification_state,identity_namespace,identity_reference)
   VALUES(captain,'motorcycle','TEST'||captain,'Test','Black','verified','test_captain_fixture','CAP'||captain)
   RETURNING id INTO vehicle;
  INSERT INTO fulfillment.vehicle_registry_selections(captain_person_id,vehicle_id,revision)
   VALUES(captain,vehicle,1);
 END IF;
END;
$$;
