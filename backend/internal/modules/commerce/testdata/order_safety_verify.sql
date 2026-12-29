-- Run after the disposable Store suspension fixture. All changes roll back.
BEGIN;
DO $test$
DECLARE
 op uuid:='00000000-0000-4000-8000-000000929003';
 customer uuid:='00000000-0000-4000-8000-000000929001';
 merchant uuid:='00000000-0000-4000-8000-000000929002';
 outsider uuid:='00000000-0000-4000-8000-000000929006';
 key1 uuid:=gen_random_uuid(); key2 uuid:=gen_random_uuid(); key3 uuid:=gen_random_uuid();
 target bigint; account_id bigint; rev bigint; v_hold bigint; payment bigint; entries bigint;
 receipt jsonb; result jsonb;
BEGIN
 target:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF target<=0 THEN RAISE EXCEPTION 'Checkout failed %',target; END IF;
 account_id:=finance.ensure_account('customer',929001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=account_id;
 IF commerce.operator_order_safety(customer,target)<>'404'::jsonb
 OR commerce.participant_order_safety(outsider,target)<>'404'::jsonb
 OR commerce.participant_order_safety(customer,target)->>'active' IS DISTINCT FROM 'false'
 OR commerce.participant_order_safety(merchant,target)->>'active' IS DISTINCT FROM 'false'
 OR commerce.command_order_safety(customer,target,0,key1,'hold','Review')<>'404'::jsonb
 OR commerce.command_order_safety(op,target,0,key1,'hold',' ')<>'400'::jsonb
 THEN RAISE EXCEPTION 'Safety authorization or validation failed'; END IF;
 receipt:=commerce.command_order_safety(op,target,0,key1,'hold','Review');
 IF receipt->>'version' IS DISTINCT FROM '1'
 OR commerce.command_order_safety(op,target,0,key1,'hold','Review') IS DISTINCT FROM receipt
 OR commerce.command_order_safety(op,target,0,key1,'hold','Changed')<>'409'::jsonb
 OR commerce.command_order_safety(op,target,1,key2,'release','Clear')<>'409'::jsonb
 OR commerce.participant_order_safety(customer,target)<>jsonb_build_object('orderId',target,'active',true)
 OR commerce.participant_order_safety(merchant,target)<>jsonb_build_object('orderId',target,'active',true)
 OR commerce.operator_order_safety(op,target)->>'reviewed' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Hold, privacy, replay or release prerequisite failed %',receipt; END IF;
 v_hold:=(receipt->>'version')::bigint;
 SELECT id INTO STRICT v_hold FROM commerce.order_safety_commands WHERE order_id=target AND version=v_hold;
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 SELECT count(*) INTO entries FROM finance.journal_entries WHERE reference_id=target;
 BEGIN
  PERFORM finance.hold_order_payment_fenced(customer,target,gen_random_uuid(),rev,100,'USD');
  RAISE EXCEPTION 'Payment bypassed hold';
 EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END;
 IF (SELECT count(*) FROM finance.journal_entries WHERE reference_id=target)<>entries
 OR (SELECT balance_minor FROM finance.accounts WHERE id=account_id)<>1000
 THEN RAISE EXCEPTION 'Held payment changed money'; END IF;
 result:=support.read_order_safety(op,v_hold);
 IF result->>'state' IS DISTINCT FROM 'open' OR result->>'active' IS DISTINCT FROM 'true'
 OR support.read_order_safety(customer,v_hold)<>'404'::jsonb
 OR support.order_safety_queue(op,NULL,'open')->'items'->0->>'id' IS DISTINCT FROM v_hold::text
 OR support.resolve_order_safety(customer,v_hold,key2,'Reviewed')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Support escalation or authorization failed %',result; END IF;
 result:=support.resolve_order_safety(op,v_hold,key2,'Reviewed');
 IF result->>'state' IS DISTINCT FROM 'resolved'
 OR support.resolve_order_safety(op,v_hold,key2,'Reviewed') IS DISTINCT FROM result
 OR support.resolve_order_safety(op,v_hold,key2,'Changed')<>'409'::jsonb
 OR commerce.operator_order_safety(op,target)->>'reviewed' IS DISTINCT FROM 'true'
 OR commerce.participant_order_safety(customer,target)->>'active' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Review replay or separation failed'; END IF;
 receipt:=commerce.command_order_safety(op,target,1,key3,'release','Clear');
 IF receipt->>'version' IS DISTINCT FROM '2'
 OR commerce.participant_order_safety(customer,target)->>'active' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Release failed %',receipt; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 payment:=finance.hold_order_payment_fenced(customer,target,gen_random_uuid(),rev,100,'USD');
 IF payment<=0 THEN RAISE EXCEPTION 'Payment after release failed %',payment; END IF;
 receipt:=commerce.command_order_safety(op,target,2,gen_random_uuid(),'hold','Second review');
 IF receipt->>'version' IS DISTINCT FROM '3' THEN RAISE EXCEPTION 'Second hold failed'; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 BEGIN
  PERFORM commerce.transition_store_order(merchant,929002,target,rev,'accept');
  RAISE EXCEPTION 'Acceptance bypassed hold';
 EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END;
 IF (SELECT status FROM commerce.orders WHERE id=target)<>'pending'
 OR (SELECT balance_minor FROM finance.accounts WHERE id=account_id)<>900
 OR support.order_safety_queue(op,NULL,'open')->'items'->0->>'version' IS DISTINCT FROM '3'
 THEN RAISE EXCEPTION 'Held order or financial state changed'; END IF;
 BEGIN
  UPDATE commerce.order_safety_commands SET reason='Changed' WHERE order_id=target;
  RAISE EXCEPTION 'Safety history was mutable';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
 BEGIN
  DELETE FROM support.order_safety_escalations e WHERE e.hold_id=v_hold;
  RAISE EXCEPTION 'Escalation was deletable';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
END $test$;
ROLLBACK;
