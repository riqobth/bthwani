\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (93001),(93002),(93003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('93001000-0000-4000-8000-000000000001',93001),
 ('93002000-0000-4000-8000-000000000002',93002),
 ('93003000-0000-4000-8000-000000000003',93003);
INSERT INTO fulfillment.captains(person_id,active) VALUES (93001,true),(93002,true);
INSERT INTO operators.operators(id,person_id,state) VALUES (93003,93003,'active');
SELECT fulfillment.upsert_captain_vehicle('93001000-0000-4000-8000-000000000001','car','H-1','Toyota','Red',0);
SELECT fulfillment.upsert_captain_vehicle('93002000-0000-4000-8000-000000000002','car','H-2','Ford','Blue',0);
INSERT INTO fulfillment.vehicle_inspection_reports(captain_person_id,request_id,vehicle_revision,vehicle_type,plate_number,make_model,findings,notes,reported_at)
SELECT 93001,md5('history-'||i)::uuid,1,'car','H-1','Toyota','none','',
       '2026-01-01'::timestamptz + (i/2)*interval '1 second'
FROM generate_series(1,105) i;
INSERT INTO fulfillment.vehicle_inspection_reports(captain_person_id,request_id,vehicle_revision,vehicle_type,plate_number,make_model,findings,notes,reported_at)
VALUES (93002,'93002000-0000-4000-8000-000000000004',1,'car','H-2','Ford','none','','2025-01-01');
DO $$
DECLARE
 captain uuid:='93001000-0000-4000-8000-000000000001';
 other uuid:='93002000-0000-4000-8000-000000000002';
 op uuid:='93003000-0000-4000-8000-000000000003';
 first_page jsonb;
 second_page jsonb;
 third_page jsonb;
 cursor_id bigint;
 foreign_id bigint;
BEGIN
 SELECT id INTO foreign_id FROM fulfillment.vehicle_inspection_reports WHERE captain_person_id=93002;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 first_page:=fulfillment.captain_vehicle_inspections(captain);
 ASSERT jsonb_array_length(first_page)=50;
 cursor_id:=(first_page->49->>'id')::bigint;
 second_page:=fulfillment.captain_vehicle_inspections_before(captain,cursor_id);
 ASSERT jsonb_array_length(second_page)=50;
 third_page:=fulfillment.captain_vehicle_inspections_before(captain,(second_page->49->>'id')::bigint);
 ASSERT jsonb_array_length(third_page)=5;
 ASSERT (SELECT count(DISTINCT r->>'id') FROM jsonb_array_elements(first_page||second_page||third_page) r)=105;
 ASSERT fulfillment.captain_vehicle_inspections_before(captain,foreign_id) IS NULL;
 ASSERT fulfillment.captain_vehicle_inspections_before(other,cursor_id) IS NULL;
 ASSERT fulfillment.operator_vehicle_inspections_before(captain,cursor_id) IS NULL;
 first_page:=fulfillment.operator_vehicle_inspections();
 ASSERT jsonb_array_length(first_page)=100;
 second_page:=fulfillment.operator_vehicle_inspections_before(op,(first_page->99->>'id')::bigint);
 ASSERT jsonb_array_length(second_page)>=6;
 ASSERT (SELECT count(DISTINCT r->>'id') FROM jsonb_array_elements(first_page||second_page) r
         WHERE (r->>'captainPersonId')::bigint IN (93001,93002))=106;
 ASSERT fulfillment.operator_vehicle_inspections_before(op,9223372036854775807) IS NULL;
 ASSERT NOT has_table_privilege('scope_runtime','fulfillment.vehicle_inspection_reports','SELECT');
END;
$$;
ROLLBACK;
