\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89951),(89952);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89951000-0000-4000-8000-000000000001',89951),
 ('89952000-0000-4000-8000-000000000001',89952);
INSERT INTO fulfillment.captains(person_id,active) VALUES (89951,true);
DO $$
DECLARE
 cap_id uuid:='89951000-0000-4000-8000-000000000001';
 other_id uuid:='89952000-0000-4000-8000-000000000001';
 v jsonb;
 op_rows jsonb;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 ASSERT fulfillment.get_captain_vehicle(cap_id) IS NULL;
 ASSERT fulfillment.upsert_captain_vehicle(other_id,'car','A-123','Toyota','White',0) IS NULL;

 v:=fulfillment.upsert_captain_vehicle(cap_id,'motorcycle','M-99','Honda','Red',0);
 ASSERT (v->>'revision')::bigint=1 AND v->>'verificationState'='pending';

 -- Reject without note fails
 BEGIN
  PERFORM fulfillment.operator_review_vehicle(89951,1,'rejected','');
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;

 v:=fulfillment.operator_review_vehicle(89951,1,'verified','مطابقة الوثائق');
 ASSERT (v->>'revision')::bigint=2 AND v->>'verificationState'='verified';

 -- Stale update conflict
 BEGIN
  PERFORM fulfillment.upsert_captain_vehicle(cap_id,'car','C-1','Toyota','Black',1);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;

 -- Updating resets verification to pending
 v:=fulfillment.upsert_captain_vehicle(cap_id,'car','C-1','Toyota','Black',2);
 ASSERT (v->>'revision')::bigint=3 AND v->>'verificationState'='pending' AND v->>'reviewNote'='';

 op_rows:=fulfillment.operator_list_vehicles();
 ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(op_rows) r WHERE (r->>'captainPersonId')::bigint=89951 AND r->>'plateNumber'='C-1');
END;
$$;
ROLLBACK;
