-- Group assignment is authorized, atomic and independently recoverable.
BEGIN;
-- Synthetic approved site for this isolated fixture.
INSERT INTO shopping.sites(name,domain,active) VALUES ('Synthetic site','shopping.example',true) ON CONFLICT(domain) DO NOTHING;
INSERT INTO identity.people(id) VALUES (994101),(994102),(994103),(994104),(994105),(994106);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('b0000000-0000-4000-8000-000000000101',994101),
 ('b0000000-0000-4000-8000-000000000102',994102),
 ('b0000000-0000-4000-8000-000000000103',994103),
 ('b0000000-0000-4000-8000-000000000104',994104),
 ('b0000000-0000-4000-8000-000000000105',994105);
INSERT INTO operators.operators(id,person_id,state) VALUES (994103,994103,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
 (994101,true,now()+interval '1 hour'),(994102,true,now()+interval '1 hour');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (994106,994106,'active');
INSERT INTO merchants.stores(id,name) VALUES (994110,'Synthetic experience');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (994110,994106);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES (9941101,gen_random_uuid(),994104,994110,'completed','USD',100);
INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES (9941101,994101,'delivered');
INSERT INTO shopping.grants(person_id,capability) VALUES
 (994103,'sourcing_manage'),(994103,'hub_receive'),(994103,'group_assign');
INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label,active) VALUES ('group_test','Synthetic',true);
INSERT INTO fulfillment.vehicle_registry_reviewers(person_id,active) VALUES (994103,true);
INSERT INTO fulfillment.vehicle_policy_publishers(person_id,active) VALUES (994103,true);
INSERT INTO fulfillment.vehicle_assignment_operators(person_id,active) VALUES (994103,true);
INSERT INTO geography.cities(id,country_code,name,created_by) VALUES (994120,'YE','Group city',994103);
INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES (994120,994120,'Group area',994103);
DO $$
DECLARE
 approved_site bigint := (SELECT (value->>'id')::bigint FROM jsonb_array_elements(shopping.list_sites(NULL,false)) WHERE value->>'domain'='shopping.example');
 cap uuid:='b0000000-0000-4000-8000-000000000101';
 other uuid:='b0000000-0000-4000-8000-000000000102';
 op uuid:='b0000000-0000-4000-8000-000000000103';
 customer uuid:='b0000000-0000-4000-8000-000000000104';
 v jsonb; vehicle bigint; selection bigint; r1 bigint; r2 bigint; g bigint; key uuid:=gen_random_uuid();
 input jsonb; result jsonb; evidence jsonb; command uuid; legacy bigint; legacy_rev bigint;
 proof1 text; proof2 text; historical bigint; historical2 bigint; regroup bigint; legacy_verified bigint;
 policy jsonb:='{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}';
BEGIN
 v:=fulfillment.register_vehicle(cap,gen_random_uuid(),'car','GROUP-101','Synthetic','white');
 vehicle:=(v->>'id')::bigint;
 PERFORM fulfillment.review_registered_vehicle(op,gen_random_uuid(),vehicle,(v->>'revision')::bigint,
  'verified','ok','group_test','GROUP101',NULL);
 v:=fulfillment.select_registered_vehicle(cap,gen_random_uuid(),vehicle,0);
 selection:=(v->>'revision')::bigint;
 PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),'store',0,policy);
 PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),'ride',0,policy);
 PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),'parcel',0,policy);
 PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),'shopping',0,policy);
 PERFORM fulfillment.activate_vehicle_assignment(op,gen_random_uuid(),1);
 SELECT id INTO r1 FROM shopping.create_request_for_site(customer,gen_random_uuid(),
  'https://shopping.example/group-one','',1,'{"kind":"manual","serviceAreaId":994120,"address":"Private one","recipientName":"Name"}',approved_site);
 SELECT id INTO r2 FROM shopping.create_request_for_site(customer,gen_random_uuid(),
  'https://shopping.example/group-two','',1,'{"kind":"manual","serviceAreaId":994120,"address":"Private two","recipientName":"Name"}',approved_site);
 FOR v IN SELECT to_jsonb(x) FROM (VALUES(r1),(r2)) x(id) LOOP
  PERFORM shopping.issue_quote_with_estimate(op,(v->>'id')::bigint,1,1,'USD',100,0,0,0,
   now()+interval '1 hour',now()+interval '1 day');
  PERFORM shopping.accept_quote(customer,(v->>'id')::bigint,2,1);
  command:=gen_random_uuid();
  PERFORM shopping.begin_purchase(op,(v->>'id')::bigint,3,command);
  PERFORM shopping.record_purchase_outcome(op,(v->>'id')::bigint,4,command,'confirmed','PO-GROUP',NULL);
  PERFORM shopping.record_hub_receipt(op,(v->>'id')::bigint,5,'sealed');
 END LOOP;
 input:=jsonb_build_array(jsonb_build_object('id',least(r1,r2),'revision',6),
  jsonb_build_object('id',greatest(r1,r2),'revision',6));
 IF jsonb_array_length(shopping.list_group_hub_items(op)->'items')<>0 THEN RAISE EXCEPTION 'Unexpected hub item'; END IF;
 IF jsonb_array_length(shopping.list_group_candidates(op)->'items')<>1 THEN
  RAISE EXCEPTION 'Only experienced eligible captain should be listed'; END IF;
 BEGIN
  PERFORM shopping.create_group(customer,gen_random_uuid(),994101,vehicle,selection,1,input);
  RAISE EXCEPTION 'Customer created a group';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 result:=shopping.create_group(op,key,994101,vehicle,selection,1,input); g:=(result->>'id')::bigint;
 IF shopping.create_group(op,key,994101,vehicle,selection,1,input)<>result THEN RAISE EXCEPTION 'Create replay changed'; END IF;
 BEGIN
  PERFORM shopping.create_group(op,key,994101,vehicle,selection,1,jsonb_build_array(input->0));
  RAISE EXCEPTION 'Changed command replayed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM shopping.create_group(op,gen_random_uuid(),994101,vehicle,selection,1,input);
  RAISE EXCEPTION 'Overlapping group created';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 IF jsonb_array_length(shopping.list_groups(cap,'captain')->'items')<>1
 OR jsonb_array_length(shopping.list_groups(other,'captain')->'items')<>0 THEN
  RAISE EXCEPTION 'Captain group scope failed'; END IF;
 IF shopping.respond_group(other,gen_random_uuid(),g,1,'accept') IS NOT NULL THEN
  RAISE EXCEPTION 'Foreign captain accepted'; END IF;
 UPDATE fulfillment.captains SET active=false WHERE person_id=994101;
 BEGIN
  PERFORM shopping.respond_group(cap,gen_random_uuid(),g,1,'accept');
  RAISE EXCEPTION 'Inactive captain accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 UPDATE fulfillment.captains SET active=true WHERE person_id=994101;
 key:=gen_random_uuid(); result:=shopping.respond_group(cap,key,g,1,'accept');
 IF shopping.respond_group(cap,key,g,1,'accept')<>result OR
  (SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE kind='shopping' AND task_id=g AND released_at IS NULL)<>1
 OR (SELECT count(*) FROM shopping.requests WHERE id IN (r1,r2) AND state='grouped_assigned')<>2 THEN
  RAISE EXCEPTION 'Group acceptance or replay failed'; END IF;
 BEGIN
  PERFORM fulfillment.reserve_vehicle_assignment('store',9941102,1,994101,vehicle,selection,1,NULL);
  RAISE EXCEPTION 'Store stole shopping vehicle';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 PERFORM shopping.cancel_group_item(op,gen_random_uuid(),g,r1,2,2);
 IF NOT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations
  WHERE kind='shopping' AND task_id=g AND released_at IS NULL) THEN RAISE EXCEPTION 'Reservation released too early'; END IF;
 PERFORM shopping.cancel_group_item(op,gen_random_uuid(),g,r2,3,2);
 IF NOT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations
  WHERE kind='shopping' AND task_id=g AND released_at IS NOT NULL)
 OR (SELECT count(*) FROM shopping.requests WHERE id IN (r1,r2) AND state='received_hub')<>2 THEN
  RAISE EXCEPTION 'Cancellation did not restore hub custody'; END IF;
 -- Physical release, customer proof, and a verified return close the group.
 input:=jsonb_build_array(jsonb_build_object('id',least(r1,r2),'revision',8),
  jsonb_build_object('id',greatest(r1,r2),'revision',8));
 g:=(shopping.create_group(op,gen_random_uuid(),994101,vehicle,selection,1,input)->>'id')::bigint;
 PERFORM shopping.respond_group(cap,gen_random_uuid(),g,1,'accept');
 IF shopping.act_group_item(other,gen_random_uuid(),g,r1,2,2,'acknowledge',NULL) IS NOT NULL THEN
  RAISE EXCEPTION 'Foreign captain acknowledged custody'; END IF;
 UPDATE shopping.grants SET revoked_at=clock_timestamp() WHERE person_id=994103 AND capability='group_assign';
 IF jsonb_array_length(shopping.list_group_hub_items(op)->'items')<>2 THEN
  RAISE EXCEPTION 'Hub-only actor cannot see custody queue'; END IF;
 UPDATE shopping.grants SET revoked_at=NULL WHERE person_id=994103 AND capability='group_assign';
 UPDATE shopping.grants SET revoked_at=clock_timestamp() WHERE person_id=994103 AND capability='hub_receive';
 BEGIN
  PERFORM shopping.list_group_hub_items(op);
  RAISE EXCEPTION 'Group-only actor saw hub queue';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE shopping.grants SET revoked_at=NULL WHERE person_id=994103 AND capability='hub_receive';
 PERFORM shopping.act_group_item(op,gen_random_uuid(),g,r1,2,2,'release','Sealed');
 IF shopping.captain_group_item_details(cap,g,r1) IS NOT NULL THEN
  RAISE EXCEPTION 'Destination disclosed before physical receipt'; END IF;
 UPDATE fulfillment.captains SET active=false WHERE person_id=994101;
 BEGIN
  PERFORM shopping.act_group_item(cap,gen_random_uuid(),g,r1,3,3,'acknowledge',NULL);
  RAISE EXCEPTION 'Inactive captain acknowledged custody';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE fulfillment.captains SET active=true WHERE person_id=994101;
 PERFORM shopping.act_group_item(cap,gen_random_uuid(),g,r1,3,3,'acknowledge',NULL);
 PERFORM shopping.act_group_item(op,gen_random_uuid(),g,r2,4,2,'release','Sealed');
 PERFORM shopping.act_group_item(cap,gen_random_uuid(),g,r2,5,3,'acknowledge',NULL);
 proof1:=shopping.captain_group_item_details(cap,g,r1)->>'proof';
 proof2:=shopping.captain_group_item_details(cap,g,r2)->>'proof';
 IF proof1 IS NULL OR proof2 IS NULL OR proof1=proof2 OR
  shopping.captain_group_item_details(other,g,r1) IS NOT NULL OR
  jsonb_array_length(shopping.customer_group_deliveries(customer)->'items')<>2 OR
  jsonb_array_length(shopping.customer_group_deliveries(other)->'items')<>0 THEN
  RAISE EXCEPTION 'Private custody projection failed'; END IF;
 BEGIN
  UPDATE fulfillment.shopping_group_proofs SET code_digest=(SELECT code_digest FROM fulfillment.shopping_group_proofs
   WHERE group_id=g AND request_id=r1) WHERE group_id=g AND request_id=r2;
  RAISE EXCEPTION 'Historical proof identity was reused';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 command:=gen_random_uuid(); result:=shopping.confirm_group_delivery(customer,command,g,r1,4,proof2);
 IF shopping.confirm_group_delivery(customer,command,g,r1,4,proof2)<>result THEN RAISE EXCEPTION 'Rejected proof replay changed'; END IF;
 BEGIN
  PERFORM shopping.confirm_group_delivery(customer,command,g,r1,4,proof1);
  RAISE EXCEPTION 'Changed rejected proof replayed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM fulfillment.shopping_group_replay(994104,command,'other',jsonb_build_array(g,r1,4));
  RAISE EXCEPTION 'Proof command reused for another operation';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 IF result->>'proofRejected'<>'true' OR
  shopping.confirm_group_delivery(customer,gen_random_uuid(),g,r1,4,proof1)->>'proofRejected'<>'true' THEN
  RAISE EXCEPTION 'Wrong item or cooldown bypassed proof'; END IF;
 UPDATE fulfillment.shopping_group_proofs SET retry_after=NULL WHERE group_id=g AND request_id=r1;
 key:=gen_random_uuid(); result:=shopping.confirm_group_delivery(customer,key,g,r1,4,proof1);
 IF shopping.confirm_group_delivery(customer,key,g,r1,4,proof1)<>result THEN RAISE EXCEPTION 'Proof replay failed'; END IF;
 BEGIN
  PERFORM shopping.confirm_group_delivery(customer,key,g,r1,4,proof2);
  RAISE EXCEPTION 'Changed proof replayed';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 UPDATE fulfillment.captains SET active=false WHERE person_id=994101;
 BEGIN
  PERFORM shopping.captain_group_item_details(cap,g,r2);
  RAISE EXCEPTION 'Inactive captain read destination';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM shopping.act_group_item(cap,gen_random_uuid(),g,r2,7,4,'return',NULL);
 PERFORM shopping.act_group_item(op,gen_random_uuid(),g,r2,8,5,'receive_return','Verified at hub');
 IF NOT EXISTS (SELECT FROM fulfillment.shopping_groups WHERE id=g AND state='closed') OR
  NOT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations
    WHERE kind='shopping' AND task_id=g AND released_at IS NOT NULL) OR
  (SELECT state FROM shopping.requests WHERE id=r1)<>'delivered' OR
  (SELECT state FROM shopping.requests WHERE id=r2)<>'received_hub' THEN
  RAISE EXCEPTION 'Mixed custody closure failed'; END IF;
 result:=finance.list_operator_shopping_evidence(op);
 IF NOT EXISTS (SELECT FROM jsonb_array_elements(result->'items') e
   WHERE (e->>'requestId')::bigint=r1 AND e->>'outcome'='delivered'
     AND e->>'settlementState'='policy_required' AND e->>'currency'='USD'
     AND (e->>'productMinor')::bigint=100 AND (e->>'quoteRevision')::bigint=1)
 OR NOT EXISTS (SELECT FROM jsonb_array_elements(result->'items') e
   WHERE (e->>'requestId')::bigint=r2 AND e->>'outcome'='returned' AND e->>'settlementState'='not_delivered')
 OR NOT EXISTS (SELECT FROM fulfillment.shopping_group_events e WHERE e.group_id=g AND e.request_id=r1
   AND e.action='confirm_delivery' AND shopping.finance_custody_evidence(e.id) IS NOT NULL)
 OR NOT EXISTS (SELECT FROM fulfillment.shopping_group_events e WHERE e.group_id=g AND e.request_id=r2
   AND e.action='receive_return' AND shopping.finance_custody_evidence(e.id) IS NOT NULL) THEN
  RAISE EXCEPTION 'Finance lost verified custody or quote evidence'; END IF;
 -- Synthetic newer return events exercise pagination without creating purchases.
 INSERT INTO fulfillment.shopping_group_events(group_id,request_id,actor_id,action,condition_note)
  SELECT g,r2,994103,'receive_return','Pagination fixture' FROM generate_series(1,51);
 result:=finance.list_operator_shopping_evidence(op);
 IF jsonb_array_length(result->'items')<>50 OR result->'next'='null'::jsonb OR
  EXISTS (SELECT FROM jsonb_array_elements(result->'items') e WHERE (e->>'requestId')::bigint=r1) THEN
  RAISE EXCEPTION 'Pagination fixture did not hide the older delivery'; END IF;
 result:=finance.list_operator_shopping_evidence_filtered(op,NULL,true);
 IF jsonb_array_length(result->'items')<>1 OR result->'next'<>'null'::jsonb OR
  (result->'items'->0->>'requestId')::bigint<>r1 OR
  result->'items'->0->>'settlementState'<>'policy_required' THEN
  RAISE EXCEPTION 'Policy attention failed to find the older delivery'; END IF;
 IF finance.list_operator_shopping_evidence_filtered(op,NULL,false)<>
    finance.list_operator_shopping_evidence(op) OR
  jsonb_array_length(finance.list_operator_shopping_evidence_filtered(op,
    (result->'items'->0->>'evidenceId')::bigint,true)->'items')<>0 THEN
  RAISE EXCEPTION 'Policy attention changed unfiltered history or cursor'; END IF;
 BEGIN
  PERFORM finance.list_operator_shopping_evidence_filtered(customer,NULL,true);
  RAISE EXCEPTION 'Customer read policy attention';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.list_operator_shopping_evidence_filtered(op,NULL,NULL);
  RAISE EXCEPTION 'Null filter accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 DELETE FROM fulfillment.shopping_group_events WHERE group_id=g AND condition_note='Pagination fixture';
 BEGIN
  PERFORM finance.list_operator_shopping_evidence(customer);
  RAISE EXCEPTION 'Customer read finance evidence';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE fulfillment.captains SET active=true WHERE person_id=994101;
 -- A later offer or decline must not erase the earlier physical return.
 evidence:=finance.list_operator_shopping_evidence(op);
 input:=jsonb_build_array(jsonb_build_object('id',r2,'revision',(SELECT revision FROM shopping.requests WHERE id=r2)));
 regroup:=(shopping.create_group(op,gen_random_uuid(),994101,vehicle,selection,1,input)->>'id')::bigint;
 IF finance.list_operator_shopping_evidence(op)<>evidence THEN RAISE EXCEPTION 'Offer hid finance evidence'; END IF;
 PERFORM shopping.respond_group(cap,gen_random_uuid(),regroup,1,'decline');
 IF finance.list_operator_shopping_evidence(op)<>evidence THEN RAISE EXCEPTION 'Decline hid finance evidence'; END IF;
 -- Reconcile an old unbound receipt only with a new physical attestation.
 SELECT id INTO legacy_verified FROM shopping.create_request_for_site(customer,gen_random_uuid(),
  'https://shopping.example/legacy-verified','',1,'{"kind":"manual","serviceAreaId":994120,"address":"Private","recipientName":"Name"}',approved_site);
 PERFORM shopping.issue_quote_with_estimate(op,legacy_verified,1,1,'USD',100,0,0,0,
  now()+interval '1 hour',now()+interval '1 day');
 PERFORM shopping.accept_quote(customer,legacy_verified,2,1);
 command:=gen_random_uuid(); PERFORM shopping.begin_purchase(op,legacy_verified,3,command);
 PERFORM shopping.record_purchase_outcome(op,legacy_verified,4,command,'confirmed','PO-LEGACY',NULL);
 INSERT INTO shopping.hub_receipts(request_id,condition_note,received_by)
  VALUES(legacy_verified,'Old receipt',994103);
 UPDATE shopping.requests SET state='group_assignment_unverified',revision=revision+1 WHERE id=legacy_verified;
 INSERT INTO fulfillment.shopping_legacy_custody(request_id,old_group,person_id,old_state,old_revision)
  VALUES(legacy_verified,'old',994101,'grouped_assigned',5);
 PERFORM shopping.resolve_legacy_group(op,gen_random_uuid(),legacy_verified,6,'New physical count');
 IF NOT EXISTS (SELECT FROM shopping.legacy_hub_attestations a
   JOIN shopping.hub_receipts h ON h.id=a.hub_receipt_id AND h.purchase_attempt_id=a.purchase_attempt_id
   WHERE a.request_id=legacy_verified AND a.previous_receipt->>'condition_note'='Old receipt'
    AND h.condition_note='New physical count')
 OR (SELECT state FROM shopping.requests WHERE id=legacy_verified)<>'received_hub' THEN
  RAISE EXCEPTION 'Legacy receipt was not preserved and rebound'; END IF;
 PERFORM shopping.create_group(op,gen_random_uuid(),994101,vehicle,selection,1,
  jsonb_build_array(jsonb_build_object('id',legacy_verified,'revision',7)));
 -- A historical delivery is unverified until its owner confirms or the hub receives it.
 INSERT INTO shopping.requests(customer_person_id,product_url,quantity,state,revision)
  VALUES(994104,'https://shopping.example/historical',1,'delivery_unverified',8) RETURNING id INTO historical;
 INSERT INTO fulfillment.shopping_legacy_custody(request_id,old_group,person_id,old_state,old_revision)
  VALUES(historical,'old',994101,'delivered',7);
 IF shopping.confirm_legacy_delivery(other,gen_random_uuid(),historical,8) IS NOT NULL THEN
  RAISE EXCEPTION 'Foreign customer confirmed historical delivery'; END IF;
 key:=gen_random_uuid(); result:=shopping.confirm_legacy_delivery(customer,key,historical,8);
 IF shopping.confirm_legacy_delivery(customer,key,historical,8)<>result OR NOT EXISTS
  (SELECT FROM fulfillment.shopping_legacy_custody WHERE request_id=historical AND resolution_kind='customer') OR
  (SELECT state FROM shopping.requests WHERE id=historical)<>'legacy_delivery_confirmed' THEN
  RAISE EXCEPTION 'Historical customer attestation failed'; END IF;
 INSERT INTO shopping.requests(customer_person_id,product_url,quantity,state,revision)
  VALUES(994104,'https://shopping.example/historical-hub',1,'delivery_unverified',8) RETURNING id INTO historical2;
 INSERT INTO fulfillment.shopping_legacy_custody(request_id,old_group,person_id,old_state,old_revision)
  VALUES(historical2,'old',994101,'delivered',7);
 PERFORM shopping.resolve_legacy_group(op,gen_random_uuid(),historical2,8,'Verified in hub');
 IF (SELECT state FROM shopping.requests WHERE id=historical2)<>'legacy_hub_unverified' THEN
  RAISE EXCEPTION 'Historical hub reconciliation failed'; END IF;
 IF NOT EXISTS (SELECT FROM shopping.list_operator_requests(op) p
   WHERE p.id=historical2 AND p.state='legacy_hub_unverified') THEN
  RAISE EXCEPTION 'Incomplete historical evidence hidden from Operator'; END IF;
 -- A historical assignment with unknown physical possession fences even
 -- legacy service assignments while the vehicle gate is inactive.
 INSERT INTO shopping.requests(customer_person_id,product_url,quantity,state,revision)
  VALUES(994104,'https://shopping.example/legacy-group',1,'group_assignment_unverified',7) RETURNING id,revision INTO legacy,legacy_rev;
 INSERT INTO fulfillment.shopping_legacy_custody(request_id,old_group,person_id,old_state,old_revision)
  VALUES(legacy,'legacy-group',994101,'grouped_assigned',legacy_rev);
 UPDATE fulfillment.vehicle_assignment_activation SET active=false,activated_by=NULL,activated_at=NULL WHERE id=1;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
  VALUES(9941102,gen_random_uuid(),994104,994110,'ready','USD',100);
 BEGIN
  INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(9941102,994101,'assigned');
  RAISE EXCEPTION 'Unresolved custody allowed another assignment';
 EXCEPTION WHEN serialization_failure THEN
  IF SQLERRM<>'Captain has unresolved shopping custody' THEN RAISE; END IF;
 END;
 UPDATE shopping.grants SET revoked_at=clock_timestamp() WHERE person_id=994103 AND capability='hub_receive';
 BEGIN
  PERFORM shopping.resolve_legacy_group(op,gen_random_uuid(),legacy,legacy_rev,'Verified at hub');
  RAISE EXCEPTION 'Single grant resolved physical custody';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 UPDATE shopping.grants SET revoked_at=NULL WHERE person_id=994103 AND capability='hub_receive';
 PERFORM shopping.resolve_legacy_group(op,gen_random_uuid(),legacy,legacy_rev,'Verified at hub');
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(9941102,994101,'assigned');
 IF NOT EXISTS (SELECT FROM fulfillment.shopping_legacy_custody WHERE request_id=legacy AND resolved_at IS NOT NULL)
  OR (SELECT state FROM shopping.requests WHERE id=legacy)<>'legacy_hub_unverified' THEN
  RAISE EXCEPTION 'Legacy physical resolution was not durable'; END IF;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF has_table_privilege(current_user,'fulfillment.shopping_group_items','UPDATE')
 OR has_function_privilege(current_user,'fulfillment.shopping_vehicle(bigint)','EXECUTE')
 OR has_function_privilege(current_user,'shopping.finance_custody_evidence(bigint)','EXECUTE')
 OR to_regprocedure('shopping.assign_local_group(uuid,bigint,bigint,text,bigint)') IS NOT NULL THEN
  RAISE EXCEPTION 'Legacy or private group authority exposed'; END IF;
 IF jsonb_array_length(shopping.list_groups('b0000000-0000-4000-8000-000000000103','operator')->'items')<>4 THEN
  RAISE EXCEPTION 'Operator readback failed'; END IF;
END;
$$;
ROLLBACK;
