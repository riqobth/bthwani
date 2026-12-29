-- Run after the disposable Store fixture. Roll back all orders and holds.
BEGIN;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000929001';
 merchant uuid:='00000000-0000-4000-8000-000000929002';
 op uuid:='00000000-0000-4000-8000-000000929003';
 outsider uuid:='00000000-0000-4000-8000-000000929006';
 first bigint; second bigint; ids bigint[]; result jsonb;
BEGIN
 first:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 second:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF first<=0 OR second<=0 OR first=second THEN RAISE EXCEPTION 'Batch fixture checkout failed'; END IF;
 ids:=ARRAY[second,first];
 result:=commerce.participant_order_safety_batch(customer,ids);
 IF result->'items'->0 IS DISTINCT FROM commerce.participant_order_safety(customer,second)
 OR result->'items'->1 IS DISTINCT FROM commerce.participant_order_safety(customer,first)
 OR commerce.participant_order_safety_batch(merchant,ids) IS DISTINCT FROM result
 OR commerce.participant_order_safety_batch(outsider,ids)<>'404'::jsonb
 OR commerce.participant_order_safety_batch(op,ids)<>'404'::jsonb
 OR commerce.participant_order_safety_batch(customer,ARRAY[first,9007199254740991::bigint])<>'404'::jsonb
 OR commerce.participant_order_safety_batch(customer,ARRAY[first,first])<>'400'::jsonb
 OR commerce.participant_order_safety_batch(customer,ARRAY[first,NULL::bigint])<>'400'::jsonb
 OR commerce.participant_order_safety_batch(customer,ARRAY[]::bigint[])<>'400'::jsonb
 OR commerce.participant_order_safety_batch(customer,array_fill(first,ARRAY[51]))<>'400'::jsonb
 OR commerce.participant_order_safety_batch(customer,ARRAY[0::bigint])<>'400'::jsonb
 THEN RAISE EXCEPTION 'Batch authorization, order or validation failed: %',result; END IF;
 result:=commerce.command_order_safety(op,first,0,gen_random_uuid(),'hold','Synthetic review');
 IF result->>'action' IS DISTINCT FROM 'hold' THEN RAISE EXCEPTION 'Batch hold setup failed'; END IF;
 result:=commerce.participant_order_safety_batch(customer,ids);
 IF result->'items'->0->>'active' IS DISTINCT FROM 'false'
 OR result->'items'->1->>'active' IS DISTINCT FROM 'true'
 OR result->'items'->1 ? 'reason'
 THEN RAISE EXCEPTION 'Batch safety state or privacy failed: %',result; END IF;
END $test$;
ROLLBACK;
