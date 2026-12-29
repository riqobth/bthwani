-- Requires the disposable store_suspension_fixture.sql. All changes roll back.
BEGIN;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000929001';
 merchant uuid:='00000000-0000-4000-8000-000000929002';
 op uuid:='00000000-0000-4000-8000-000000929003';
 captain uuid:='00000000-0000-4000-8000-000000929010';
 k1 uuid:=gen_random_uuid(); k2 uuid:=gen_random_uuid();
 target bigint; offered bigint; rev bigint; entries bigint; r jsonb; receipt jsonb;
BEGIN
 target:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF target<=0 THEN RAISE EXCEPTION 'Checkout failed %',target; END IF;
 offered:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF offered<=0 THEN RAISE EXCEPTION 'Offer fixture checkout failed'; END IF;
 INSERT INTO identity.people(id) VALUES(929010);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(captain,929010);
 INSERT INTO fulfillment.captains(person_id,active) VALUES(929010,true);
 -- Set up physical custody without manufacturing any financial posting.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='ready' WHERE id=target;
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage,handoff_code)
 VALUES(target,929010,'picked_up','12345678');
 UPDATE commerce.orders SET status='ready' WHERE id=offered;
 INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at) VALUES(offered,'offered',clock_timestamp()+interval '5 minutes');
 INSERT INTO fulfillment.pickup_locations(order_id,store_name,city,address) VALUES(target,'Store','City','Return address');
 PERFORM set_config('session_replication_role','origin',true);
 IF EXISTS(SELECT FROM fulfillment.captain_board WHERE provider_subject=captain AND order_id=target
  AND (pickup_address IS NOT NULL OR custody_return_available)) THEN RAISE EXCEPTION 'Unheld pickup address exposed'; END IF;
 r:=commerce.command_order_safety(op,target,0,gen_random_uuid(),'hold','Safety review');
 IF r->>'version' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Hold failed %',r; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 SELECT count(*) INTO entries FROM finance.journal_entries WHERE reference_id=target;
 IF fulfillment.command_store_custody_return(customer,target,NULL,rev,k1,'request','Unsafe')<>'404'::jsonb
 OR fulfillment.command_store_custody_return(merchant,target,929002,rev,k2,'confirm','Received')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Unauthorized or premature return'; END IF;
 receipt:=fulfillment.command_store_custody_return(captain,target,NULL,rev,k1,'request','Unsafe');
 IF receipt->>'action' IS DISTINCT FROM 'request'
 OR fulfillment.command_store_custody_return(captain,target,NULL,rev,k1,'request','Unsafe') IS DISTINCT FROM receipt
 OR fulfillment.command_store_custody_return(captain,target,NULL,rev,k1,'request','Changed')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Request replay failed %',receipt; END IF;
 -- A suspended Captain retains only the held custody task for recovery.
 IF EXISTS(SELECT FROM fulfillment.captain_tasks WHERE provider_subject=captain AND order_id=offered)
 THEN RAISE EXCEPTION 'Suspended captain saw unrelated offer'; END IF;
 UPDATE fulfillment.captains SET active=false WHERE person_id=929010;
 IF NOT EXISTS(SELECT FROM fulfillment.captain_tasks WHERE provider_subject=captain AND order_id=target AND stage='picked_up')
 OR NOT EXISTS(SELECT FROM fulfillment.captain_board WHERE provider_subject=captain AND order_id=target
  AND custody_return_available AND pickup_address='Return address' AND delivery_address IS NULL AND recipient_name IS NULL
  AND delivery_latitude IS NULL AND delivery_longitude IS NULL AND handoff_code='')
 OR (SELECT count(*) FROM fulfillment.captain_tasks WHERE provider_subject=captain)<>1
 THEN RAISE EXCEPTION 'Suspended custodian access failed'; END IF;
 SELECT id INTO STRICT rev FROM commerce.order_safety_commands WHERE order_id=target AND version=1;
 r:=support.resolve_order_safety(op,rev,gen_random_uuid(),'Reviewed');
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 BEGIN
  PERFORM commerce.command_order_safety(op,target,1,gen_random_uuid(),'release','Clear');
  RAISE EXCEPTION 'Pending return was released';
 EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END;
 receipt:=fulfillment.command_store_custody_return(merchant,target,929002,rev,k2,'confirm','Received');
 IF receipt->>'action' IS DISTINCT FROM 'confirm'
 OR fulfillment.command_store_custody_return(merchant,target,929002,rev,k2,'confirm','Received') IS DISTINCT FROM receipt
 OR fulfillment.read_store_custody_return(captain,target,NULL)->>'state' IS DISTINCT FROM 'returned'
 OR fulfillment.read_store_custody_return(merchant,target,929002)->>'state' IS DISTINCT FROM 'returned'
 OR (SELECT stage FROM fulfillment.deliveries WHERE order_id=target) IS DISTINCT FROM 'returned'
 OR NOT commerce.order_safety_active(target)
 OR (SELECT status FROM commerce.orders WHERE id=target) IS DISTINCT FROM 'ready'
 OR (SELECT count(*) FROM finance.journal_entries WHERE reference_id=target)<>entries
 THEN RAISE EXCEPTION 'Receipt or financial preservation failed %',receipt; END IF;
 -- An ordinary release must never reopen the returned delivery.
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 BEGIN
  PERFORM commerce.command_order_safety(op,target,1,gen_random_uuid(),'release','Clear');
  RAISE EXCEPTION 'Returned order was released';
 EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END;
 IF (SELECT revision FROM commerce.orders WHERE id=target)<>rev OR NOT commerce.order_safety_active(target)
 THEN RAISE EXCEPTION 'Release changed returned order'; END IF;
 BEGIN
  DELETE FROM fulfillment.store_custody_return_events WHERE order_id=target;
  RAISE EXCEPTION 'Return evidence was mutable';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
END $test$;
ROLLBACK;
