\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96901),(96902),(96903);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96901000-0000-4000-8000-000000000001',96901),
 ('96902000-0000-4000-8000-000000000002',96902),
 ('96903000-0000-4000-8000-000000000003',96903);
INSERT INTO operators.operators(id,person_id,state) VALUES (96901,96901,'active'),(96903,96903,'suspended');
INSERT INTO fulfillment.captains(person_id,active) VALUES (96902,true);
DO $$
DECLARE op uuid:='96901000-0000-4000-8000-000000000001';
 cap uuid:='96902000-0000-4000-8000-000000000002';
 blocked uuid:='96903000-0000-4000-8000-000000000003';
 req uuid:='96904000-0000-4000-8000-000000000004';
 day date:=timezone('Asia/Aden',clock_timestamp())::date;
 m jsonb;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','TEST-1','Toyota','Red',0);
 ASSERT fulfillment.record_vehicle_maintenance(cap,req,96902,1,'service',day,'Oil changed') IS NULL;
 ASSERT fulfillment.vehicle_maintenance_page(blocked,NULL) IS NULL;
 BEGIN
  PERFORM fulfillment.record_vehicle_maintenance(op,req,96902,1,'service',day+1,'Oil changed');
  RAISE EXCEPTION 'future date accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 m:=fulfillment.record_vehicle_maintenance(op,req,96902,1,'service',day,'Oil changed');
 ASSERT m->>'plateNumber'='TEST-1' AND m->>'category'='service';
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','TEST-2','Toyota','Red',1);
 ASSERT fulfillment.record_vehicle_maintenance(op,req,96902,1,'service',day,'Oil changed')=m;
 BEGIN
  PERFORM fulfillment.record_vehicle_maintenance(op,req,96902,1,'repair',day,'Oil changed');
  RAISE EXCEPTION 'changed intent accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM fulfillment.record_vehicle_maintenance(op,'96905000-0000-4000-8000-000000000005',96902,1,'service',day,'Oil changed');
  RAISE EXCEPTION 'stale vehicle accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT fulfillment.vehicle_maintenance_page(op,NULL)=jsonb_build_array(m);
 ASSERT fulfillment.vehicle_maintenance_page(op,9223372036854775807)='404'::jsonb;
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_maintenance','SELECT');
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_maintenance','INSERT');
 ASSERT NOT has_function_privilege('scope_runtime','fulfillment.maintenance_json(fulfillment.vehicle_maintenance)','EXECUTE');
END;
$$;
ROLLBACK;
