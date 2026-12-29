-- Run after checkout_saleable_verify.sql in the isolated verification database.
-- Synthetic policy and all order/financial mutations are rolled back.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
INSERT INTO operators.operators(id,person_id,state) VALUES(902003,902003,'active');
DO $test$
DECLARE
 operator_id uuid:='00000000-0000-4000-8000-000000902003';
 customer uuid:='00000000-0000-4000-8000-000000902001';
 owner_id uuid:='00000000-0000-4000-8000-000000902002';
 request uuid:='00000000-0000-4000-8000-000000987001';
 policy jsonb; next_policy jsonb; target_order bigint; held bigint; account_id bigint;
 events jsonb; event_id bigint; old_escalation bigint; journal_count bigint; stock_qty numeric;
BEGIN
 IF commerce.operator_order_attention_policy(operator_id)<>'null'::jsonb
  OR commerce.operator_order_attention_policy(customer)<>'404'::jsonb
  OR commerce.publish_order_attention_policy(customer,request,0,60,120,60)<>'404'::jsonb
  OR commerce.publish_order_attention_policy(operator_id,request,0,59,120,60)<>'400'::jsonb
  OR commerce.publish_order_attention_policy(operator_id,request,0,60,60,60)<>'400'::jsonb
  OR commerce.publish_order_attention_policy(operator_id,request,0,60,120,2592001)<>'400'::jsonb
 THEN RAISE EXCEPTION 'Unconfigured policy, authorization or bounds failed'; END IF;
 policy:=commerce.publish_order_attention_policy(operator_id,request,0,60,120,60);
 IF (policy->>'version')::bigint IS NULL OR commerce.operator_order_attention_policy(operator_id)<>policy
  OR commerce.publish_order_attention_policy(operator_id,request,0,60,120,60)<>policy
  OR commerce.publish_order_attention_policy(operator_id,request,0,60,121,60)<>'409'::jsonb
  OR commerce.publish_order_attention_policy(operator_id,'00000000-0000-4000-8000-000000987002',0,60,120,60)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Policy publish, replay or CAS failed: %',policy; END IF;
 target_order:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000987003',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF target_order<=0 OR (SELECT policy_version FROM commerce.order_attention WHERE order_id=target_order)
   IS DISTINCT FROM (policy->>'version')::bigint
 THEN RAISE EXCEPTION 'Checkout did not capture policy: %',target_order; END IF;
 IF commerce.operator_order_attention_status(customer,target_order)<>'404'::jsonb
  OR commerce.operator_order_attention_status(operator_id,9007199254740991)<>'404'::jsonb
  OR (commerce.operator_order_attention_status(operator_id,target_order)->>'policyVersion')::bigint
     IS DISTINCT FROM (policy->>'version')::bigint
  OR commerce.operator_order_attention_status(operator_id,target_order)->>'reminderDueAt' IS NOT NULL
 THEN RAISE EXCEPTION 'Attention status authorization or capture failed'; END IF;
 -- An older order without a snapshot remains unconfigured after publication.
 UPDATE commerce.order_attention SET policy_version=NULL WHERE order_id=target_order;
 IF commerce.operator_order_attention_status(operator_id,target_order)->>'policyVersion' IS NOT NULL
  OR commerce.operator_order_attention_status(operator_id,target_order)->>'acceptEscalationDueAt' IS NOT NULL
 THEN RAISE EXCEPTION 'Unconfigured order inferred a policy'; END IF;
 UPDATE commerce.order_attention SET policy_version=(policy->>'version')::bigint WHERE order_id=target_order;
 next_policy:=commerce.publish_order_attention_policy(operator_id,'00000000-0000-4000-8000-000000987002',
  (policy->>'version')::bigint,90,180,90);
 IF (next_policy->>'version')::bigint IS NULL OR (next_policy->>'version')::bigint=(policy->>'version')::bigint
  OR (SELECT policy_version FROM commerce.order_attention WHERE order_id=target_order)<>(policy->>'version')::bigint
 THEN RAISE EXCEPTION 'Published policy changed an existing order'; END IF;
 events:=commerce.evaluate_order_attention(target_order);
 IF events<>'[]'::jsonb
  OR (SELECT eligible_at FROM commerce.order_attention WHERE order_id=target_order) IS NOT NULL
 THEN RAISE EXCEPTION 'Unfunded order started the deadline'; END IF;
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=account_id;
 held:=finance.hold_order_payment_fenced(customer,target_order,'00000000-0000-4000-8000-000000987004',1,100,'USD');
 events:=commerce.evaluate_order_attention(target_order);
 IF held<=0 OR events<>'[]'::jsonb
  OR (SELECT eligible_at FROM commerce.order_attention WHERE order_id=target_order) IS NULL
 THEN RAISE EXCEPTION 'Funded order did not start the deadline: %',held; END IF;
 IF commerce.operator_order_attention_status(operator_id,target_order)->>'reminderDueAt' IS NULL
  OR commerce.operator_order_attention_status(operator_id,target_order)->>'acceptEscalationDueAt' IS NULL
 THEN RAISE EXCEPTION 'Eligible order deadlines not projected'; END IF;
 -- An expired reserved lot makes the order ineligible and resets the clock.
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1
  WHERE id='00000000-0000-4000-8000-000000902009';
 events:=commerce.evaluate_order_attention(target_order);
 IF events<>'[]'::jsonb
  OR (SELECT eligible_at FROM commerce.order_attention WHERE order_id=target_order) IS NOT NULL
 THEN RAISE EXCEPTION 'Expired lot did not reset eligibility'; END IF;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+1
  WHERE id='00000000-0000-4000-8000-000000902009';
 PERFORM commerce.evaluate_order_attention(target_order);
 UPDATE commerce.order_attention SET eligible_at=clock_timestamp()-interval '121 seconds' WHERE order_id=target_order;
 SELECT count(*) INTO journal_count FROM finance.journal_entries;
 SELECT available_qty INTO stock_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006';
 events:=commerce.evaluate_order_attention(target_order);
 IF jsonb_array_length(events)<>2 OR events<>commerce.evaluate_order_attention(target_order)
  OR NOT EXISTS(SELECT FROM commerce.order_attention_events WHERE order_id=target_order AND kind='store_reminder')
  OR NOT EXISTS(SELECT FROM commerce.order_attention_events WHERE order_id=target_order AND kind='accept_escalation')
  OR (SELECT status FROM commerce.orders WHERE id=target_order)<>'pending'
  OR (SELECT count(*) FROM finance.journal_entries)<>journal_count
  OR (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006')<>stock_qty
 THEN RAISE EXCEPTION 'Deadline event, replay or financial/stock invariant failed: %',events; END IF;
 SELECT id INTO event_id FROM commerce.order_attention_events e WHERE e.order_id=target_order AND e.kind='store_reminder';
 IF NOT commerce.order_attention_visible(event_id) OR NOT commerce.finish_order_attention_event(event_id)
  OR NOT commerce.finish_order_attention_event(event_id)
 THEN RAISE EXCEPTION 'Reminder visibility or finish replay failed'; END IF;
 -- A completed receipt from an earlier eligibility period must never revive.
 SELECT id INTO old_escalation FROM commerce.order_attention_events e
  WHERE e.order_id=target_order AND e.kind='accept_escalation';
 IF NOT commerce.finish_order_attention_event(old_escalation) THEN RAISE EXCEPTION 'Escalation finish failed'; END IF;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1
  WHERE id='00000000-0000-4000-8000-000000902009';
 PERFORM commerce.evaluate_order_attention(target_order);
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+1
  WHERE id='00000000-0000-4000-8000-000000902009';
 events:=commerce.evaluate_order_attention(target_order);
 IF events<>'[]'::jsonb OR commerce.order_attention_visible(event_id)
  OR commerce.order_attention_visible(old_escalation)
 THEN RAISE EXCEPTION 'Old receipts revived before the new deadline'; END IF;
 UPDATE commerce.order_attention SET eligible_at=clock_timestamp()-interval '121 seconds' WHERE order_id=target_order;
 events:=commerce.evaluate_order_attention(target_order);
 IF jsonb_array_length(events)<>2 OR commerce.order_attention_visible(event_id)
  OR commerce.order_attention_visible(old_escalation)
  OR EXISTS(SELECT FROM commerce.order_attention_events e WHERE e.order_id=target_order
    AND e.generation=1 AND e.state='pending')
 THEN RAISE EXCEPTION 'New eligibility period did not create distinct events: %',events; END IF;
 IF commerce.transition_store_order(owner_id,902002,target_order,1,'accept')<>2 THEN
  RAISE EXCEPTION 'Acceptance failed'; END IF;
 events:=commerce.evaluate_order_attention(target_order);
 IF events<>'[]'::jsonb OR commerce.order_attention_visible(event_id)
  OR NOT EXISTS(SELECT FROM commerce.order_attention_events e WHERE e.order_id=target_order
   AND e.kind='accept_escalation' AND e.state='suppressed')
 THEN RAISE EXCEPTION 'Acceptance did not suppress stale events'; END IF;
 IF commerce.transition_store_order(owner_id,902002,target_order,2,'mark_ready')<>3 THEN
  RAISE EXCEPTION 'Pickup ready transition failed'; END IF;
 events:=commerce.evaluate_order_attention(target_order);
 IF jsonb_array_length(events)<>1 OR events->0->>'kind'<>'pickup_ready' THEN
  RAISE EXCEPTION 'Pickup ready signal missing: %',events; END IF;
 IF commerce.operator_order_attention_status(operator_id,target_order)->>'pickupEscalationDueAt' IS NULL
 THEN RAISE EXCEPTION 'Pickup deadline not projected'; END IF;
 UPDATE commerce.order_attention SET pickup_ready_at=clock_timestamp()-interval '61 seconds' WHERE order_id=target_order;
 events:=commerce.evaluate_order_attention(target_order);
 IF jsonb_array_length(events)<>2 OR NOT EXISTS(SELECT FROM commerce.order_attention_events e
   WHERE e.order_id=target_order AND e.kind='pickup_escalation')
 THEN RAISE EXCEPTION 'Pickup escalation missing: %',events; END IF;
 SELECT id INTO event_id FROM commerce.order_attention_events e WHERE e.order_id=target_order AND e.kind='pickup_ready';
 IF commerce.transition_store_order(owner_id,902002,target_order,3,'complete')<>4 THEN
  RAISE EXCEPTION 'Completion failed'; END IF;
 events:=commerce.evaluate_order_attention(target_order);
 IF commerce.order_attention_visible(event_id) OR events<>'[]'::jsonb
 THEN RAISE EXCEPTION 'Completion did not suppress pickup events'; END IF;
END;
$test$;
ROLLBACK;
