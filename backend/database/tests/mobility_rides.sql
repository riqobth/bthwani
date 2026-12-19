\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89931),(89932),(89933);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89931000-0000-4000-8000-000000000001',89931),
 ('89932000-0000-4000-8000-000000000001',89932),
 ('89933000-0000-4000-8000-000000000001',89933);
INSERT INTO fulfillment.captains(person_id,active) VALUES (89932,true);
DO $$
DECLARE
 cust uuid:='89931000-0000-4000-8000-000000000001';
 cap uuid:='89932000-0000-4000-8000-000000000001';
 other uuid:='89933000-0000-4000-8000-000000000001';
 r jsonb;
 rid bigint;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 r:=mobility.request_ride(cust,1,'كريتر',2,'المعلا','economy');
 rid:=(r->>'id')::bigint;
 ASSERT r->>'status'='requested' AND r->>'captainPersonId' IS NULL AND (r->>'revision')::bigint=1;
 ASSERT jsonb_array_length(mobility.list_customer_rides(other))=0;
 ASSERT mobility.captain_list_rides(other) IS NULL;
 ASSERT jsonb_array_length(mobility.captain_list_rides(cap))>=1;

 r:=mobility.captain_transition_ride(cap,rid,1,'accept');
 ASSERT r->>'status'='assigned' AND (r->>'captainPersonId')::bigint=89932 AND (r->>'revision')::bigint=2;
 r:=mobility.captain_transition_ride(cap,rid,2,'arrive');
 ASSERT r->>'status'='arrived' AND (r->>'revision')::bigint=3;
 r:=mobility.captain_transition_ride(cap,rid,3,'start');
 ASSERT r->>'status'='in_progress' AND (r->>'revision')::bigint=4;

 -- Cannot cancel once in progress
 BEGIN
  PERFORM mobility.cancel_customer_ride(cust,rid,4);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;

 r:=mobility.captain_transition_ride(cap,rid,4,'complete');
 ASSERT r->>'status'='completed' AND (r->>'revision')::bigint=5;
 ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(mobility.operator_list_rides()) x WHERE (x->>'id')::bigint=rid);
END;
$$;
ROLLBACK;
