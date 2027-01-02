-- Run inside a transaction that is rolled back. Only prerequisites are fixtures.
DO $$
DECLARE
 customer uuid; op uuid; cap uuid; area bigint; site bigint; vehicle bigint;
 sel bigint; ident bigint; policy_version bigint; result jsonb; grp bigint;
 req bigint; rev bigint; qr bigint; item_rev bigint; group_rev bigint; ev bigint;
 requests jsonb:='[]'; ids bigint[]:=ARRAY[]::bigint[]; proof text; n integer;
 wallet uuid:=gen_random_uuid(); first_entry bigint; second_entry bigint; service_name text;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=1;
 SELECT provider_subject INTO STRICT op FROM identity.identity_links WHERE person_id=5;
 SELECT provider_subject INTO STRICT cap FROM identity.identity_links WHERE person_id=7102;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE active ORDER BY id LIMIT 1;
 INSERT INTO fulfillment.vehicle_registry_reviewers(person_id,active) VALUES(5,true)
 ON CONFLICT(person_id) DO UPDATE SET active=true;
 INSERT INTO fulfillment.vehicle_policy_publishers(person_id,active) VALUES(5,true)
 ON CONFLICT(person_id) DO UPDATE SET active=true;
 INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label,active)
 VALUES('shopping_verify','Synthetic verification',true) ON CONFLICT DO NOTHING;
 UPDATE fulfillment.captains SET active=true,available_until=clock_timestamp()+interval '1 hour' WHERE person_id=7102;
 result:=fulfillment.register_vehicle(cap,gen_random_uuid(),'motorcycle','SHOP-GROUP-TEST','Synthetic','white');
 vehicle:=(result->>'id')::bigint;
 PERFORM fulfillment.review_registered_vehicle(op,gen_random_uuid(),vehicle,1,'verified','ok','shopping_verify',upper(replace(gen_random_uuid()::text,'-','')),NULL);
 SELECT revision INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=7102;
 result:=fulfillment.select_registered_vehicle(cap,gen_random_uuid(),vehicle,coalesce(sel,0));
 SELECT revision INTO STRICT sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=7102;
 SELECT identity_revision INTO STRICT ident FROM fulfillment.registered_vehicles WHERE id=vehicle;
 SELECT version INTO STRICT policy_version FROM fulfillment.vehicle_service_policy_heads WHERE service='shopping';
 PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),'shopping',policy_version,
  '{"vehicleTypes":["motorcycle"],"documents":[],"timeZone":"UTC"}'::jsonb);
 INSERT INTO fulfillment.vehicle_assignment_operators(person_id,active) VALUES(5,true)
 ON CONFLICT(person_id) DO UPDATE SET active=true;
 IF NOT (SELECT active FROM fulfillment.vehicle_assignment_activation WHERE id=1) THEN
  FOR service_name IN SELECT unnest(ARRAY['store','ride','parcel']) LOOP
   SELECT version INTO STRICT policy_version FROM fulfillment.vehicle_service_policy_heads WHERE fulfillment.vehicle_service_policy_heads.service=service_name;
   IF policy_version=0 THEN
    PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),service_name,0,
     '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}'::jsonb);
   END IF;
  END LOOP;
  PERFORM fulfillment.activate_vehicle_assignment(op,gen_random_uuid(),
   (SELECT revision FROM fulfillment.vehicle_assignment_activation WHERE id=1));
 END IF;
 -- Synthetic prior store delivery establishes the experience prerequisite.
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage)
 SELECT o.id,7102,'delivered' FROM commerce.orders o
 WHERE NOT EXISTS(SELECT FROM fulfillment.deliveries d WHERE d.order_id=o.id) ORDER BY o.id LIMIT 1;
 IF fulfillment.shopping_vehicle(7102) IS NULL THEN RAISE EXCEPTION 'Synthetic captain ineligible'; END IF;
 result:=shopping.save_site(op,0,gen_random_uuid(),NULL,'اختبار المجموعة','group-verify.example',true);
 site:=(result->>'id')::bigint;
 INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id,merchant_id)
 VALUES('synthetic-a',wallet,'customer',1,NULL);
 PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a',gen_random_uuid(),wallet,'confirmed','USD',20000,0,20000);
 FOR n IN 1..2 LOOP
  SELECT id,revision INTO STRICT req,rev FROM shopping.create_request_for_site(customer,gen_random_uuid(),
   'https://group-verify.example/item'||n,'',1,
   jsonb_build_object('kind','manual','serviceAreaId',area,'address','عنوان تجريبي','recipientName','عميل تجريبي'),site);
  qr:=shopping.issue_quote_with_estimate(op,req,rev,1,'USD',1000,200,100,300,
   clock_timestamp()+interval '1 day',clock_timestamp()+interval '5 days');
  rev:=finance.accept_shopping_quote(customer,req,qr,1,'full',1600);
  result:=NULL;
  DECLARE command uuid:=gen_random_uuid();
  BEGIN
   rev:=shopping.begin_purchase(op,req,rev,command);
   rev:=shopping.record_purchase_outcome(op,req,rev,command,'confirmed','group-test-'||n,NULL);
  END;
  rev:=shopping.record_hub_receipt(op,req,rev,'سليم تجريبي');
  ids:=array_append(ids,req);
  requests:=requests||jsonb_build_array(jsonb_build_object('id',req,'revision',rev));
 END LOOP;
 result:=fulfillment.create_group(op,gen_random_uuid(),7102,vehicle,sel,ident,requests);
 grp:=(result->>'id')::bigint;
 PERFORM fulfillment.respond_group(cap,gen_random_uuid(),grp,1,'accept');
 FOR n IN 1..2 LOOP
  req:=ids[n];
  SELECT revision INTO STRICT group_rev FROM fulfillment.shopping_groups WHERE id=grp;
  SELECT revision INTO STRICT item_rev FROM fulfillment.shopping_group_items WHERE group_id=grp AND request_id=req;
  PERFORM fulfillment.act_group_item(op,gen_random_uuid(),grp,req,group_rev,item_rev,'release','سليم تجريبي');
  SELECT revision INTO STRICT group_rev FROM fulfillment.shopping_groups WHERE id=grp;
  SELECT revision INTO STRICT item_rev FROM fulfillment.shopping_group_items WHERE group_id=grp AND request_id=req;
  PERFORM fulfillment.act_group_item(cap,gen_random_uuid(),grp,req,group_rev,item_rev,'acknowledge',NULL);
  SELECT revision INTO STRICT item_rev FROM fulfillment.shopping_group_items WHERE group_id=grp AND request_id=req;
  SELECT code INTO STRICT proof FROM fulfillment.shopping_group_proofs WHERE group_id=grp AND request_id=req;
  PERFORM fulfillment.confirm_group_delivery(customer,gen_random_uuid(),grp,req,item_rev,proof);
  SELECT id INTO STRICT ev FROM fulfillment.shopping_group_events WHERE group_id=grp AND request_id=req AND action='confirm_delivery';
  result:=finance.clear_shopping_delivery(op,ev);
  IF finance.clear_shopping_delivery(op,ev)<>result OR
   (SELECT count(*) FROM finance.journal_entries WHERE reference_type='shopping_settle' AND reference_id=req)<>1 THEN
   RAISE EXCEPTION 'Settlement replay failed for %',req;
  END IF;
  IF n=1 THEN first_entry:=(result->>'entryId')::bigint;
  ELSE second_entry:=(result->>'entryId')::bigint; END IF;
 END LOOP;
 IF first_entry=second_entry OR (SELECT state FROM fulfillment.shopping_groups WHERE id=grp)<>'closed' THEN
  RAISE EXCEPTION 'Group did not close with independent settlements';
 END IF;
END $$;
