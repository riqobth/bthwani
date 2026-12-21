\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (98701),(98702),(98703);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('98701000-0000-4000-8000-000000000001',98701),
 ('98702000-0000-4000-8000-000000000001',98702),
 ('98703000-0000-4000-8000-000000000001',98703);
INSERT INTO operators.operators(id,person_id,state) VALUES (98701,98701,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (98703,true,now()+interval '1 hour');
DO $$
DECLARE
 op uuid:='98701000-0000-4000-8000-000000000001';
 cust uuid:='98702000-0000-4000-8000-000000000001';
 cap uuid:='98703000-0000-4000-8000-000000000001';
 city bigint; area bigint; target bigint; r jsonb;
BEGIN
 city:=geography.create_city(op,'YE','Ride eligibility city');
 area:=geography.create_service_area(op,city,'Ride eligibility area');
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','RE-700','Toyota','White',0);
 r:=mobility.request_ride(cust,area,'Pickup',area,'Dropoff','economy',gen_random_uuid());
 target:=(r->>'id')::bigint;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(mobility.captain_list_rides(cap)) x WHERE (x->>'id')::bigint=target);
 -- Inactive service area hides offer and blocks acceptance.
 ASSERT geography.update_service_area(op,area,1,'Ride eligibility area',false)=2;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(mobility.captain_list_rides(cap)) x WHERE (x->>'id')::bigint=target);
 BEGIN
  PERFORM mobility.captain_transition_ride(cap,target,1,'accept');
  ASSERT false,'inactive area ride accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 -- Reactivating area restores offer.
 ASSERT geography.update_service_area(op,area,2,'Ride eligibility area',true)=3;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(mobility.captain_list_rides(cap)) x WHERE (x->>'id')::bigint=target);
 -- Inactive city hides offer and blocks acceptance.
 ASSERT geography.update_city(op,city,1,'YE','Ride eligibility city',false)=2;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(mobility.captain_list_rides(cap)) x WHERE (x->>'id')::bigint=target);
 BEGIN
  PERFORM mobility.captain_transition_ride(cap,target,1,'accept');
  ASSERT false,'inactive city ride accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 -- Reactivating city restores offer and allows acceptance.
 ASSERT geography.update_city(op,city,2,'YE','Ride eligibility city',true)=3;
 r:=mobility.captain_transition_ride(cap,target,1,'accept');
 ASSERT r->>'status'='assigned';
 -- Deactivating area after assignment keeps custody visible and completable.
 ASSERT geography.update_service_area(op,area,3,'Ride eligibility area',false)=4;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(mobility.captain_list_rides(cap)) x WHERE (x->>'id')::bigint=target);
 r:=mobility.captain_transition_ride(cap,target,2,'arrive');
 ASSERT r->>'status'='arrived';
 r:=mobility.captain_transition_ride(cap,target,3,'start');
 ASSERT r->>'status'='in_progress';
 r:=mobility.captain_transition_ride(cap,target,4,'complete');
 ASSERT r->>'status'='completed';
END;
$$;
ROLLBACK;
