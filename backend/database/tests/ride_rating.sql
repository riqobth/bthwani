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
 city bigint; area bigint; id bigint; r jsonb; rated jsonb;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 city:=geography.create_city(op,'YE','Rating city');
 area:=geography.create_service_area(op,city,'Rating area');
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','RA-700','Toyota','White',0);
 r:=mobility.request_ride(cust,area,'Pickup',area,'Dropoff','economy');
 id:=(r->>'id')::bigint;
 ASSERT r->'rating'='null'::jsonb;
 BEGIN
  PERFORM mobility.rate_customer_ride(cust,id,5);
  ASSERT false,'uncompleted ride rated';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM mobility.rate_customer_ride(cust,id,0);
  ASSERT false,'invalid rating accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 r:=mobility.operator_quote_ride(id,1,1200,'YER');
 r:=mobility.approve_customer_ride_fare(cust,id,2);
 r:=mobility.captain_transition_ride(cap,id,3,'accept');
 r:=mobility.captain_transition_ride(cap,id,4,'arrive');
 r:=mobility.captain_transition_ride(cap,id,5,'start');
 r:=mobility.captain_transition_ride(cap,id,6,'complete');
 ASSERT r->>'status'='completed';
 ASSERT mobility.rate_customer_ride(other,id,5) IS NULL;
 rated:=mobility.rate_customer_ride(cust,id,5);
 ASSERT rated->>'rating'='5' AND (rated->>'revision')::bigint=8;
 ASSERT mobility.rate_customer_ride(cust,id,5)=rated;
 BEGIN
  PERFORM mobility.rate_customer_ride(cust,id,1);
  ASSERT false,'rating changed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(mobility.customer_ride_history(cust,NULL,id)->'items') x WHERE x=rated);
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(mobility.customer_ride_history(other,NULL,id)->'items') x WHERE x->>'id'=id::text);
END;
$$;
ROLLBACK;
