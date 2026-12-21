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
 blocked uuid:='96803000-0000-4000-8000-000000000003'; req uuid:=gen_random_uuid();
 day date:=timezone('Asia/Aden',clock_timestamp())::date; s jsonb; m jsonb; done jsonb; sid bigint;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','SCHED-1','Toyota','Red',0);
 ASSERT fulfillment.maintenance_schedule_command(cap,req,'create',96802,1,'service',30,day,NULL,NULL,NULL) IS NULL;
 ASSERT fulfillment.maintenance_schedule_page(blocked,NULL) IS NULL;
 s:=fulfillment.maintenance_schedule_command(op,req,'create',96802,1,'service',30,day,NULL,NULL,NULL);
 sid:=(s->>'id')::bigint;
 ASSERT s->>'nextDue'=to_char(day,'YYYY-MM-DD') AND s->>'revision'='1';
 ASSERT fulfillment.maintenance_schedule_command(op,req,'create',96802,1,'service',30,day,NULL,NULL,NULL)=s;
 ASSERT fulfillment.maintenance_schedule_command(op,req,'create',96802,1,'service',31,day,NULL,NULL,NULL)='409'::jsonb;
 ASSERT fulfillment.maintenance_schedule_command(op,gen_random_uuid(),'create',96802,1,'service',30,day,NULL,NULL,NULL)='409'::jsonb;
 m:=fulfillment.record_vehicle_maintenance(op,gen_random_uuid(),96802,1,'service',day,'Service');
 done:=fulfillment.maintenance_schedule_command(op,gen_random_uuid(),'complete',NULL,NULL,NULL,NULL,NULL,sid,1,(m->>'id')::bigint);
 ASSERT done->>'nextDue'=to_char(day+30,'YYYY-MM-DD') AND done->>'revision'='2';
 ASSERT fulfillment.maintenance_schedule_command(op,gen_random_uuid(),'complete',NULL,NULL,NULL,NULL,NULL,sid,2,(m->>'id')::bigint)='409'::jsonb;
 ASSERT fulfillment.maintenance_schedule_command(op,gen_random_uuid(),'pause',NULL,NULL,NULL,NULL,NULL,sid,1,NULL)='409'::jsonb;
 s:=fulfillment.maintenance_schedule_command(op,gen_random_uuid(),'pause',NULL,NULL,NULL,NULL,NULL,sid,2,NULL);
 ASSERT s->>'active'='false';
 s:=fulfillment.maintenance_schedule_command(op,gen_random_uuid(),'resume',NULL,NULL,NULL,NULL,NULL,sid,3,NULL);
 ASSERT s->>'active'='true' AND s->>'revision'='4';
 ASSERT fulfillment.maintenance_schedule_page(op,NULL)=jsonb_build_array(s);
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','SCHED-2','Toyota','Red',1);
 ASSERT fulfillment.maintenance_schedule_command(op,gen_random_uuid(),'complete',NULL,NULL,NULL,NULL,NULL,sid,4,(m->>'id')::bigint)='409'::jsonb;
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.maintenance_schedules','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.maintenance_schedule_commands','SELECT,INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
