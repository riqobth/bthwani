-- The new policy is independent and document changes fence eligibility.
BEGIN;
INSERT INTO identity.people(id) VALUES (993101),(993102),(993103),(993104);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('a0000000-0000-4000-8000-000000000101',993101),
 ('a0000000-0000-4000-8000-000000000102',993102),
 ('a0000000-0000-4000-8000-000000000103',993103),
 ('a0000000-0000-4000-8000-000000000104',993104);
INSERT INTO operators.operators(id,person_id,state) VALUES
 (993102,993102,'active'),(993103,993103,'active'),(993104,993104,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until)
 VALUES (993101,true,now()+interval '1 hour');
INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label,active) VALUES ('hub_test','Synthetic',true);
INSERT INTO fulfillment.vehicle_registry_reviewers(person_id,active) VALUES (993103,true);
INSERT INTO fulfillment.vehicle_policy_publishers(person_id,active) VALUES (993102,true);
INSERT INTO fulfillment.vehicle_assignment_operators(person_id,active) VALUES (993104,true);
INSERT INTO fulfillment.vehicle_assignment_document_reviewers(person_id,active) VALUES (993103,true);
DO $$
DECLARE
 cap uuid := 'a0000000-0000-4000-8000-000000000101';
 publisher uuid := 'a0000000-0000-4000-8000-000000000102';
 reviewer uuid := 'a0000000-0000-4000-8000-000000000103';
 operator uuid := 'a0000000-0000-4000-8000-000000000104';
 base jsonb := '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}';
 shopping_policy jsonb := '{"vehicleTypes":["car"],"documents":[{"type":"vehicle_registration","expiry":"inclusive"}],"timeZone":"UTC"}';
 v jsonb; vehicle bigint; selection bigint; old_doc bigint; new_doc bigint;
 registered fulfillment.registered_vehicles;
BEGIN
 BEGIN
  PERFORM fulfillment.validate_vehicle_service_policy('shopping',
   '{"vehicleTypes":[null],"documents":[],"timeZone":"UTC"}');
  RAISE EXCEPTION 'null vehicle type accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM fulfillment.validate_vehicle_service_policy('shopping',
   '{"vehicleTypes":["car"],"documents":[{"type":null,"expiry":"inclusive"}],"timeZone":"UTC"}');
  RAISE EXCEPTION 'null document type accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM fulfillment.validate_vehicle_service_policy('shopping',
   '{"vehicleTypes":["car"],"documents":[{"type":"insurance","expiry":null}],"timeZone":"UTC"}');
  RAISE EXCEPTION 'null expiry accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM fulfillment.validate_vehicle_service_policy('shopping',
   '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC","extra":true}');
  RAISE EXCEPTION 'unknown policy field accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF (SELECT version FROM fulfillment.vehicle_service_policy_heads WHERE service='shopping')<>0 THEN
  RAISE EXCEPTION 'shopping policy must start unpublished'; END IF;
 v:=fulfillment.register_vehicle(cap,gen_random_uuid(),'car','SHOP-100','Synthetic','white');
 vehicle:=(v->>'id')::bigint;
 PERFORM fulfillment.review_registered_vehicle(reviewer,gen_random_uuid(),vehicle,(v->>'revision')::bigint,
  'verified','ok','hub_test','SHOPREF',NULL);
 v:=fulfillment.select_registered_vehicle(cap,gen_random_uuid(),vehicle,0);
 selection:=(v->>'revision')::bigint;
 SELECT * INTO registered FROM fulfillment.registered_vehicles WHERE id=vehicle;
 BEGIN
  PERFORM fulfillment.check_vehicle_assignment_policy('shopping',registered);
  RAISE EXCEPTION 'unpublished shopping policy allowed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM fulfillment.publish_vehicle_service_policy(operator,gen_random_uuid(),'shopping',0,shopping_policy);
  RAISE EXCEPTION 'ungranted policy published';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM fulfillment.publish_vehicle_service_policy(publisher,gen_random_uuid(),'store',0,base);
 PERFORM fulfillment.publish_vehicle_service_policy(publisher,gen_random_uuid(),'ride',0,base);
 PERFORM fulfillment.publish_vehicle_service_policy(publisher,gen_random_uuid(),'parcel',0,base);
 v:=fulfillment.activate_vehicle_assignment(operator,gen_random_uuid(),1);
 IF NOT (v->>'active')::boolean THEN RAISE EXCEPTION 'shopping head blocked existing activation'; END IF;
 PERFORM fulfillment.publish_vehicle_service_policy(publisher,gen_random_uuid(),'shopping',0,shopping_policy);
 IF (SELECT version FROM fulfillment.vehicle_service_policy_heads WHERE service='store')<>1 THEN
  RAISE EXCEPTION 'shopping publication changed Store policy'; END IF;
 -- Historical duplicates: the newer pending record supersedes the old verified one.
 INSERT INTO fulfillment.assignment_documents(captain_person_id,vehicle_id,identity_revision,doc_type,doc_number,expires_on,state)
  VALUES (993101,vehicle,1,'vehicle_registration','OLD',current_date+30,'verified') RETURNING id INTO old_doc;
 INSERT INTO fulfillment.assignment_documents(captain_person_id,vehicle_id,identity_revision,doc_type,doc_number,expires_on,state)
  VALUES (993101,vehicle,1,'vehicle_registration','NEW',current_date+30,'pending') RETURNING id INTO new_doc;
 BEGIN
  PERFORM fulfillment.check_vehicle_assignment_policy('shopping',registered);
  RAISE EXCEPTION 'superseded verified document allowed assignment';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM fulfillment.review_assignment_document(reviewer,gen_random_uuid(),old_doc,1,'verified','old');
  RAISE EXCEPTION 'superseded document review accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 PERFORM fulfillment.review_assignment_document(reviewer,gen_random_uuid(),new_doc,1,'verified','current');
 IF fulfillment.check_vehicle_assignment_policy('shopping',registered)<>1 THEN
  RAISE EXCEPTION 'verified shopping policy did not allow vehicle'; END IF;
 v:=fulfillment.reserve_vehicle_assignment('shopping',993100,1,993101,vehicle,selection,1,NULL);
 BEGIN
  PERFORM fulfillment.reserve_vehicle_assignment('store',993101,1,993101,vehicle,selection,1,NULL);
  RAISE EXCEPTION 'shopping reservation did not fence Store assignment';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 PERFORM fulfillment.finish_vehicle_assignment('shopping',993100,(v->>'reservationId')::bigint,'cancelled');
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF has_function_privilege(current_user,'fulfillment.reserve_vehicle_assignment(text,bigint,bigint,bigint,bigint,bigint,bigint,text)','EXECUTE')
  OR has_table_privilege(current_user,'fulfillment.assignment_documents','UPDATE') THEN
  RAISE EXCEPTION 'private assignment authority exposed'; END IF;
 IF (fulfillment.get_operator_vehicle_service_policy('a0000000-0000-4000-8000-000000000102','shopping')->>'version')::bigint<>1 THEN
  RAISE EXCEPTION 'shopping policy readback missing'; END IF;
END;
$$;
ROLLBACK;
