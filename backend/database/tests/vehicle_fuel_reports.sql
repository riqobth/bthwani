\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96801),(96802),(96803);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96801000-0000-4000-8000-000000000001',96801),
 ('96802000-0000-4000-8000-000000000002',96802),
 ('96803000-0000-4000-8000-000000000003',96803);
INSERT INTO operators.operators(id,person_id,state) VALUES (96801,96801,'active'),(96803,96803,'suspended');
INSERT INTO fulfillment.captains(person_id,active) VALUES (96802,true);
DO $$
DECLARE op uuid:='96801000-0000-4000-8000-000000000001'; cap uuid:='96802000-0000-4000-8000-000000000002';
 blocked uuid:='96803000-0000-4000-8000-000000000003'; req uuid:='96804000-0000-4000-8000-000000000004';
 day date:=timezone('Asia/Aden',clock_timestamp())::date; r jsonb;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','FUEL-1','Toyota','Red',0);
 ASSERT fulfillment.record_vehicle_fuel(cap,req,96802,1,'petrol',12550,0,day,'Receipt 1') IS NULL;
 ASSERT fulfillment.vehicle_fuel_page(blocked,NULL) IS NULL;
 BEGIN
  PERFORM fulfillment.record_vehicle_fuel(op,req,96802,1,'petrol',0,0,day,'Receipt 1');
  RAISE EXCEPTION 'zero volume accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM fulfillment.record_vehicle_fuel(op,req,96802,1,'petrol',12550,0,day+1,'Receipt 1');
  RAISE EXCEPTION 'future date accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 r:=fulfillment.record_vehicle_fuel(op,req,96802,1,'petrol',12550,0,day,'Receipt 1');
 ASSERT r->>'volumeMl'='12550' AND r->>'odometerKm'='0' AND r->>'plateNumber'='FUEL-1';
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','FUEL-2','Toyota','Red',1);
 ASSERT fulfillment.record_vehicle_fuel(op,req,96802,1,'petrol',12550,0,day,'Receipt 1')=r;
 BEGIN
  PERFORM fulfillment.record_vehicle_fuel(op,req,96802,1,'petrol',12551,0,day,'Receipt 1');
  RAISE EXCEPTION 'changed volume accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM fulfillment.record_vehicle_fuel(op,'96805000-0000-4000-8000-000000000005',96802,1,'petrol',12550,0,day,'Receipt 1');
  RAISE EXCEPTION 'stale vehicle accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT fulfillment.vehicle_fuel_page(op,NULL)=jsonb_build_array(r);
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_fuel_reports','SELECT');
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_fuel_reports','INSERT');
END;
$$;
ROLLBACK;
