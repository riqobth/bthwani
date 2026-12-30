-- Run after checkout_saleable_verify.sql in the disposable verification database.
BEGIN;
INSERT INTO operators.operators(id,person_id,state) VALUES(902003,902003,'active');
DO $test$
DECLARE
 operator_id uuid:='00000000-0000-4000-8000-000000902003';
 customer uuid:='00000000-0000-4000-8000-000000902001';
 request uuid:='00000000-0000-4000-8000-000000987101';
 policy jsonb; next_policy jsonb; before_order bigint; after_order bigint;
BEGIN
 IF commerce.operator_cancellation_policy(operator_id)<>'null'::jsonb
  OR commerce.operator_cancellation_policy(customer)<>'404'::jsonb
  OR commerce.publish_cancellation_policy(customer,request,0,true,false,false,true)<>'404'::jsonb
  OR commerce.publish_cancellation_policy(operator_id,request,0,NULL,false,false,true)<>'400'::jsonb
  OR commerce.publish_cancellation_policy(operator_id,NULL,0,true,false,false,true)<>'400'::jsonb
 THEN RAISE EXCEPTION 'Unconfigured policy, authorization or validation failed'; END IF;
 before_order:=commerce.create_order_on_stock_typed(customer,902002,
  '00000000-0000-4000-8000-000000987102',ARRAY[902002::bigint],ARRAY[1],
  NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 IF before_order<=0 OR NOT EXISTS(SELECT FROM commerce.order_cancellation_snapshots
  WHERE order_id=before_order AND policy_version IS NULL)
 THEN RAISE EXCEPTION 'Unconfigured checkout snapshot failed: %',before_order; END IF;
 policy:=commerce.publish_cancellation_policy(operator_id,request,0,true,false,false,true);
 IF (policy->>'version')::bigint IS NULL OR policy->'customerPending'<>'true'::jsonb
  OR policy->'customerReady'<>'false'::jsonb OR commerce.operator_cancellation_policy(operator_id)<>policy
  OR commerce.publish_cancellation_policy(operator_id,request,0,true,false,false,true)<>policy
  OR commerce.publish_cancellation_policy(operator_id,request,0,true,false,true,true)<>'409'::jsonb
  OR commerce.publish_cancellation_policy(operator_id,'00000000-0000-4000-8000-000000987103',0,true,false,false,true)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Publish, replay or compare-and-swap failed: %',policy; END IF;
 after_order:=commerce.create_order_on_stock_typed(customer,902002,
  '00000000-0000-4000-8000-000000987104',ARRAY[902002::bigint],ARRAY[1],
  NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 IF after_order<=0 OR (SELECT policy_version FROM commerce.order_cancellation_snapshots WHERE order_id=after_order)
  IS DISTINCT FROM (policy->>'version')::bigint
 THEN RAISE EXCEPTION 'Configured checkout snapshot failed: %',after_order; END IF;
 next_policy:=commerce.publish_cancellation_policy(operator_id,'00000000-0000-4000-8000-000000987105',
  (policy->>'version')::bigint,false,true,true,false);
 IF (next_policy->>'version')::bigint IS NULL
  OR (SELECT policy_version FROM commerce.order_cancellation_snapshots WHERE order_id=after_order)
     IS DISTINCT FROM (policy->>'version')::bigint
  OR (SELECT policy_version FROM commerce.order_cancellation_snapshots WHERE order_id=before_order) IS NOT NULL
  OR commerce.publish_cancellation_policy(operator_id,request,0,true,false,false,true)<>policy
 THEN RAISE EXCEPTION 'Publication changed captured policy or replay'; END IF;
 BEGIN
  UPDATE commerce.order_cancellation_policies SET customer_ready=true WHERE version=(policy->>'version')::bigint;
  RAISE EXCEPTION 'Policy was mutable';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL;
 END;
 BEGIN
  DELETE FROM commerce.order_cancellation_snapshots WHERE order_id=after_order;
  RAISE EXCEPTION 'Snapshot was mutable';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL;
 END;
 IF commerce.operator_order_cancellation_policy(operator_id,before_order)
   IS DISTINCT FROM jsonb_build_object('orderId',before_order,'policy',NULL)
  OR commerce.operator_order_cancellation_policy(operator_id,after_order)
   IS DISTINCT FROM jsonb_build_object('orderId',after_order,'policy',policy)
  OR commerce.operator_order_cancellation_policy(customer,after_order)<>'404'::jsonb
  OR commerce.operator_order_cancellation_policy(operator_id,9007199254740991)<>'404'::jsonb
  OR commerce.operator_order_cancellation_policy(operator_id,0)<>'400'::jsonb
 THEN RAISE EXCEPTION 'Captured cancellation readback or access failed'; END IF;
 UPDATE operators.operators SET state='suspended' WHERE person_id=902003;
 IF commerce.operator_order_cancellation_policy(operator_id,after_order)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked operator retained snapshot access'; END IF;
 IF commerce.operator_cancellation_policy(operator_id)<>'404'::jsonb
  OR commerce.publish_cancellation_policy(operator_id,request,0,true,false,false,true)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked operator retained access'; END IF;
END;
$test$;
ROLLBACK;
