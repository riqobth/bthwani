-- Synthetic scoped order attention. Run after 00388 on a disposable database.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (998701),(998702),(998703),(998704),(998705);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000998701',998701),('00000000-0000-4000-8000-000000998702',998702),
 ('00000000-0000-4000-8000-000000998703',998703),('00000000-0000-4000-8000-000000998704',998704),
 ('00000000-0000-4000-8000-000000998705',998705);
INSERT INTO operators.operators(id,person_id,state) VALUES (998704,998704,'active'),(998705,998705,'suspended');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (998702,998702,'active');
INSERT INTO merchants.stores(id,name) VALUES (998702,'Synthetic attention store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (998702,998702);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (998702,998702);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method)
 OVERRIDING SYSTEM VALUE VALUES
 (998720,'00000000-0000-4000-8000-000000998720',998701,998702,'pending','USD',0,'pickup'),
 (998721,'00000000-0000-4000-8000-000000998721',998701,998702,'ready','USD',0,'pickup');
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source) VALUES (998720,0,'preview_default');
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000998701';
 merchant uuid:='00000000-0000-4000-8000-000000998702';
 outsider uuid:='00000000-0000-4000-8000-000000998703';
 op uuid:='00000000-0000-4000-8000-000000998704';
 suspended uuid:='00000000-0000-4000-8000-000000998705';
 p jsonb; v bigint; reminder bigint; ready bigint; accept_escalation bigint; pickup_escalation bigint;
 notice bigint; escalation bigint; result jsonb; key uuid:=gen_random_uuid(); entries bigint; stock bigint;
BEGIN
 SELECT count(*) INTO entries FROM finance.journal_entries;
 SELECT count(*) INTO stock FROM inventory.movements;
 p:=commerce.publish_order_attention_policy(op,gen_random_uuid(),0,60,120,180);
 v:=(p->>'version')::bigint;
 IF v IS NULL THEN RAISE EXCEPTION 'Policy publication failed: %',p; END IF;
 INSERT INTO commerce.order_attention(order_id,policy_version,eligible_at,pickup_ready_at,eligibility_generation) VALUES
 (998720,v,clock_timestamp()-interval '10 minutes',NULL,1),(998721,v,NULL,clock_timestamp()-interval '10 minutes',0);
 INSERT INTO commerce.order_attention_events(order_id,policy_version,kind,due_at,generation) VALUES
 (998720,v,'store_reminder',clock_timestamp()-interval '5 minutes',1) RETURNING id INTO reminder;
 INSERT INTO commerce.order_attention_events(order_id,policy_version,kind,due_at,generation) VALUES
 (998720,v,'accept_escalation',clock_timestamp()-interval '4 minutes',1) RETURNING id INTO accept_escalation;
 INSERT INTO commerce.order_attention_events(order_id,policy_version,kind,due_at) VALUES
 (998721,v,'pickup_ready',clock_timestamp()-interval '6 minutes') RETURNING id INTO ready;
 INSERT INTO commerce.order_attention_events(order_id,policy_version,kind,due_at) VALUES
 (998721,v,'pickup_escalation',clock_timestamp()-interval '3 minutes') RETURNING id INTO pickup_escalation;
 IF NOT notifications.record_order_attention(reminder) OR NOT notifications.record_order_attention(ready)
  OR notifications.record_order_attention(accept_escalation) OR NOT support.record_order_attention(accept_escalation)
  OR NOT support.record_order_attention(pickup_escalation) OR support.record_order_attention(ready)
 THEN RAISE EXCEPTION 'Event routing failed'; END IF;
 IF NOT notifications.record_order_attention(reminder) OR NOT support.record_order_attention(accept_escalation)
  OR (SELECT count(*) FROM notifications.order_attention_receipts WHERE event_id IN (reminder,ready))<>2
  OR (SELECT count(*) FROM support.order_attention_escalations WHERE event_id IN (accept_escalation,pickup_escalation))<>2
 THEN RAISE EXCEPTION 'Duplicate event handling failed'; END IF;
 PERFORM commerce.finish_order_attention_event(x) FROM unnest(ARRAY[reminder,ready,accept_escalation,pickup_escalation]) x;
 result:=notifications.order_attention_history(merchant,998702,NULL);
 IF jsonb_array_length(result->'items')<>1 OR result->'items'->0->>'kind'<>'store_reminder'
  OR notifications.order_attention_history(outsider,998702,NULL)<>'404'::jsonb
  OR notifications.order_attention_history(outsider,NULL,NULL)->'items'<>'[]'::jsonb
 THEN RAISE EXCEPTION 'Merchant scope failed: %',result; END IF;
 notice:=(result->'items'->0->>'id')::bigint;
 IF notifications.read_order_attention(customer,NULL,notice)<>'404'::jsonb
  OR notifications.read_order_attention(merchant,998702,notice)->>'read'<>'true'
  OR notifications.read_order_attention(merchant,998702,notice)->>'read'<>'true'
 THEN RAISE EXCEPTION 'Merchant read failed'; END IF;
 result:=notifications.order_attention_history(customer,NULL,NULL);
 IF jsonb_array_length(result->'items')<>1 OR result->'items'->0->>'kind'<>'pickup_ready'
  OR result->'items'->0->>'read'<>'false' THEN RAISE EXCEPTION 'Customer scope failed: %',result; END IF;
 notice:=(result->'items'->0->>'id')::bigint;
 IF notifications.read_order_attention(outsider,NULL,notice)<>'404'::jsonb
  OR notifications.read_order_attention(customer,NULL,notice)->>'read'<>'true'
 THEN RAISE EXCEPTION 'Customer read failed'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=998702 AND store_id=998702;
 IF notifications.order_attention_history(merchant,998702,NULL)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Revoked Store grant leaked'; END IF;
 IF support.order_attention_queue(customer,NULL,'open')<>'404'::jsonb
  OR support.order_attention_queue(suspended,NULL,'open')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Operator scope failed'; END IF;
 result:=support.order_attention_queue(op,NULL,'open');
 IF jsonb_array_length(result->'items')<>2 THEN RAISE EXCEPTION 'Support queue failed: %',result; END IF;
 SELECT id INTO escalation FROM support.order_attention_escalations WHERE event_id=pickup_escalation;
 IF support.read_order_attention(customer,escalation)<>'404'::jsonb
  OR support.resolve_order_attention(customer,escalation,key,'Reviewed')<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unauthorized Support access'; END IF;
 result:=support.resolve_order_attention(op,escalation,key,'Reviewed');
 IF result->>'state'<>'resolved' OR result->>'active'<>'false'
  OR support.resolve_order_attention(op,escalation,key,'Reviewed')<>result
  OR support.resolve_order_attention(op,escalation,key,'Changed')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Resolution replay failed: %',result; END IF;
 UPDATE commerce.orders SET status='accepted' WHERE id=998720;
 IF notifications.order_attention_history(merchant,998702,NULL)<>'404'::jsonb
  OR support.resolve_order_attention(op,(SELECT id FROM support.order_attention_escalations WHERE event_id=accept_escalation),
   gen_random_uuid(),'Stale')<>'409'::jsonb
  OR jsonb_array_length(support.order_attention_queue(op,NULL,'open')->'items')<>0
 THEN RAISE EXCEPTION 'Stale escalation was actionable'; END IF;
 IF (SELECT count(*) FROM finance.journal_entries)<>entries OR (SELECT count(*) FROM inventory.movements)<>stock
 THEN RAISE EXCEPTION 'Attention changed finance or stock'; END IF;
END;
$test$;
ROLLBACK;
