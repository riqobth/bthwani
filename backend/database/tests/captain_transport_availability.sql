\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96601),(96602),(96603),(96604);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96601000-0000-4000-8000-000000000001',96601),
 ('96602000-0000-4000-8000-000000000001',96602),
 ('96603000-0000-4000-8000-000000000001',96603),
 ('96604000-0000-4000-8000-000000000001',96604);
INSERT INTO operators.operators(id,person_id,state) VALUES (96604,96604,'active');
INSERT INTO fulfillment.captains(person_id,active) VALUES (96602,true),(96603,true);
DO $$
DECLARE
 customer uuid:='96601000-0000-4000-8000-000000000001';
 captain uuid:='96602000-0000-4000-8000-000000000001';
 other uuid:='96603000-0000-4000-8000-000000000001';
 op uuid:='96604000-0000-4000-8000-000000000001';
 city bigint; area bigint; r jsonb; p jsonb; rid bigint; pid bigint;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 city:=geography.create_city(op,'YE','مدينة اختبار التوفر');
 area:=geography.create_service_area(op,city,'منطقة اختبار التوفر');
 r:=mobility.request_ride(customer,area,'منزل',area,'مكتب','economy'); rid:=(r->>'id')::bigint;
 p:=logistics.create_parcel_request(customer,area,'منزل',area,'مكتب','مستلم','طرد'); pid:=(p->>'id')::bigint;
 p:=logistics.operator_update_parcel(pid,1,'quoted',1500,'YER','');
 ASSERT mobility.captain_list_rides(captain)='[]'::jsonb;
 ASSERT logistics.captain_list_parcels(captain)='[]'::jsonb;
 BEGIN
  PERFORM mobility.captain_transition_ride(captain,rid,1,'accept');
  ASSERT false,'unavailable ride acceptance';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 BEGIN
  PERFORM logistics.captain_transition_parcel(captain,pid,2,'accept');
  ASSERT false,'unavailable parcel acceptance';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 ASSERT fulfillment.set_availability(captain,1,60)=2;
 ASSERT EXISTS (SELECT FROM jsonb_array_elements(mobility.captain_list_rides(captain)) x WHERE (x->>'id')::bigint=rid);
 ASSERT EXISTS (SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) x WHERE (x->>'id')::bigint=pid);
 r:=mobility.captain_transition_ride(captain,rid,1,'accept');
 p:=logistics.captain_transition_parcel(captain,pid,2,'accept');
 ASSERT fulfillment.set_availability(captain,2,0)=3;
 r:=mobility.request_ride(customer,area,'منزل آخر',area,'مكتب','economy');
 p:=logistics.create_parcel_request(customer,area,'منزل آخر',area,'مكتب','مستلم','طرد');
 p:=logistics.operator_update_parcel((p->>'id')::bigint,1,'quoted',100,'YER','');
 ASSERT jsonb_array_length(mobility.captain_list_rides(captain))=1;
 ASSERT jsonb_array_length(logistics.captain_list_parcels(captain))=1;
 ASSERT mobility.captain_list_rides(other)='[]'::jsonb;
 ASSERT logistics.captain_list_parcels(other)='[]'::jsonb;
 r:=mobility.captain_transition_ride(captain,rid,2,'arrive');
 r:=mobility.captain_transition_ride(captain,rid,3,'start');
 r:=mobility.captain_transition_ride(captain,rid,4,'complete');
 ASSERT r->>'status'='completed';
 p:=logistics.captain_transition_parcel(captain,pid,3,'pickup');
 p:=logistics.captain_transition_parcel(captain,pid,4,'deliver');
 ASSERT p->>'status'='delivered';
END;
$$;
ROLLBACK;
