\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96701),(96702),(96703);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96701000-0000-4000-8000-000000000001',96701),
 ('96702000-0000-4000-8000-000000000002',96702),
 ('96703000-0000-4000-8000-000000000003',96703);
INSERT INTO fulfillment.captains(person_id,active) VALUES (96701,true),(96702,true);
INSERT INTO operators.operators(id,person_id,state) VALUES (96703,96703,'active');
DO $$
DECLARE cap uuid:='96701000-0000-4000-8000-000000000001'; other uuid:='96702000-0000-4000-8000-000000000002';
 op uuid:='96703000-0000-4000-8000-000000000003'; r jsonb; d date:=DATE '2027-01-15';
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','CAP-1','Toyota','Red',0);
 PERFORM fulfillment.upsert_captain_vehicle(other,'car','CAP-2','Toyota','Red',0);
 ASSERT fulfillment.captain_maintenance_reminder(op,false,NULL,NULL) IS NULL;
 r:=fulfillment.captain_maintenance_reminder(cap,false,NULL,NULL);
 ASSERT r->>'revision'='0' AND r->'nextDue'='null'::jsonb;
 r:=fulfillment.captain_maintenance_reminder(cap,true,0,d);
 ASSERT r->>'revision'='1' AND r->>'nextDue'='2027-01-15';
 ASSERT fulfillment.captain_maintenance_reminder(cap,true,0,d)=r;
 ASSERT fulfillment.captain_maintenance_reminder(cap,true,0,d+1)='409'::jsonb;
 ASSERT fulfillment.captain_maintenance_reminder(other,false,NULL,NULL)->>'revision'='0';
 r:=fulfillment.captain_maintenance_reminder(cap,true,1,NULL);
 ASSERT r->>'revision'='2' AND r->'nextDue'='null'::jsonb;
 ASSERT fulfillment.captain_maintenance_reminder(cap,true,1,NULL)=r;
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.captain_maintenance_reminders','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege('scope_runtime','fulfillment.vehicle_maintenance_page(uuid,bigint)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime','fulfillment.maintenance_schedule_page(uuid,bigint)','EXECUTE');
END;
$$;
ROLLBACK;
