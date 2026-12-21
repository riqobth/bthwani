\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (92701),(92702);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92701000-0000-4000-8000-000000000001',92701),
 ('92702000-0000-4000-8000-000000000002',92702);
INSERT INTO fulfillment.captains(person_id,active) VALUES (92701,true),(92702,true);
DO $$
DECLARE
    captain uuid := '92701000-0000-4000-8000-000000000001';
    other uuid := '92702000-0000-4000-8000-000000000002';
    request_id uuid := '92703000-0000-4000-8000-000000000003';
    report jsonb;
    replay jsonb;
BEGIN
    EXECUTE 'SET LOCAL ROLE scope_runtime';
    ASSERT fulfillment.submit_vehicle_inspection(captain,request_id,1,'none','') IS NULL;
    PERFORM fulfillment.upsert_captain_vehicle(captain,'car','TEST-1','Toyota','Red',0);
    PERFORM fulfillment.upsert_captain_vehicle(other,'van','TEST-2','Ford','Blue',0);
    BEGIN
        PERFORM fulfillment.submit_vehicle_inspection(captain,request_id,1,'reported','');
        RAISE EXCEPTION 'missing findings accepted';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    report := fulfillment.submit_vehicle_inspection(captain,request_id,1,'reported','Brake noise');
    ASSERT report->>'plateNumber'='TEST-1' AND report->>'findings'='reported'
       AND (report->>'vehicleRevision')::bigint=1;
    ASSERT jsonb_array_length(fulfillment.captain_vehicle_inspections(captain))=1;
    ASSERT jsonb_array_length(fulfillment.captain_vehicle_inspections(other))=0;
    PERFORM fulfillment.upsert_captain_vehicle(captain,'car','TEST-3','Toyota','Red',1);
    replay := fulfillment.submit_vehicle_inspection(captain,request_id,1,'reported','Brake noise');
    ASSERT replay=report;
    BEGIN
        PERFORM fulfillment.submit_vehicle_inspection(captain,request_id,1,'none','');
        RAISE EXCEPTION 'changed request accepted';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;
    BEGIN
        PERFORM fulfillment.submit_vehicle_inspection(captain,'92704000-0000-4000-8000-000000000004',1,'none','');
        RAISE EXCEPTION 'stale vehicle accepted';
    EXCEPTION WHEN serialization_failure THEN NULL;
    END;
    ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(fulfillment.operator_vehicle_inspections()) r
        WHERE r->>'id'=report->>'id' AND r->>'plateNumber'='TEST-1');
    ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_inspection_reports','SELECT');
    ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_inspection_reports','INSERT');
    ASSERT NOT has_function_privilege('scope_runtime','fulfillment.inspection_report_json(fulfillment.vehicle_inspection_reports)','EXECUTE');
END;
$$;
ROLLBACK;
