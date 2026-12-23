\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (98801),(98802),(98803),(98804);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('98801000-0000-4000-8000-000000000001',98801),
 ('98802000-0000-4000-8000-000000000001',98802),
 ('98803000-0000-4000-8000-000000000001',98803),
 ('98804000-0000-4000-8000-000000000001',98804);
INSERT INTO operators.operators(id,person_id,state) VALUES (98801,98801,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (98803,true,now()+interval '1 hour');
DO $$
DECLARE
 op uuid:='98801000-0000-4000-8000-000000000001';
 cust uuid:='98802000-0000-4000-8000-000000000001';
 cap uuid:='98803000-0000-4000-8000-000000000001';
 other uuid:='98804000-0000-4000-8000-000000000001';
 city bigint; area bigint; id bigint; r jsonb;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 city:=geography.create_city(op,'YE','Fare city');
 area:=geography.create_service_area(op,city,'Fare area');
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','FA-700','Toyota','White',0);
 r:=mobility.request_ride(cust,area,'Pickup',area,'Dropoff','economy');
 id:=(r->>'id')::bigint;
 ASSERT mobility.captain_list_rides(cap)='[]'::jsonb;
 BEGIN
  PERFORM mobility.captain_transition_ride(cap,id,1,'accept');
  ASSERT false,'unquoted ride accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 r:=mobility.operator_quote_ride(id,1,1200,'YER');
 ASSERT (r->>'revision')::bigint=2 AND r->>'fareApproved'='false';
 ASSERT mobility.approve_customer_ride_fare(other,id,2) IS NULL;
 r:=mobility.approve_customer_ride_fare(cust,id,2);
 ASSERT (r->>'revision')::bigint=3 AND r->>'fareApproved'='true';
 ASSERT mobility.approve_customer_ride_fare(cust,id,2)=r;
 r:=mobility.operator_quote_ride(id,3,1500,'YER');
 ASSERT r->>'fareApproved'='false';
 BEGIN
  PERFORM mobility.approve_customer_ride_fare(cust,id,2);
  ASSERT false,'stale fare approved';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT mobility.captain_list_rides(cap)='[]'::jsonb;
 r:=mobility.approve_customer_ride_fare(cust,id,4);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(mobility.captain_list_rides(cap)) x
  WHERE (x->>'id')::bigint=id AND (x->>'fareMinor')::bigint=1500 AND NOT (x ? 'pickupAddress'));
 r:=mobility.captain_transition_ride(cap,id,5,'accept');
 ASSERT r->>'status'='assigned' AND r->>'fareMinor'='1500';
 BEGIN
  PERFORM mobility.operator_quote_ride(id,6,2000,'YER');
  ASSERT false,'assigned fare changed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
END;
$$;
ROLLBACK;
