-- Requires the disposable store_suspension_fixture.sql. All changes roll back.
BEGIN;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000929001';
 operator uuid:='00000000-0000-4000-8000-000000929003';
 captain uuid:='00000000-0000-4000-8000-000000929010';
 session_key uuid:=gen_random_uuid(); fresh_key uuid:=gen_random_uuid();
 target bigint; hold_id bigint; result jsonb;
BEGIN
 target:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF target<=0 THEN RAISE EXCEPTION 'Checkout failed %',target; END IF;
 INSERT INTO identity.people(id) VALUES(929010);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(captain,929010);
 INSERT INTO fulfillment.captains(person_id,active) VALUES(929010,true);
 -- Set up an authorized delivery without creating financial or custody effects.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='ready' WHERE id=target;
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(target,929010,'authorized');
 PERFORM set_config('session_replication_role','origin',true);
 IF fulfillment.start_live_location(captain,target,session_key)<>200
 OR fulfillment.write_live_location(captain,target,session_key,12,44)<>200
 OR (SELECT count(*) FROM fulfillment.read_live_location(customer,target))<>1
 THEN RAISE EXCEPTION 'Initial location failed'; END IF;
 result:=commerce.command_order_safety(operator,target,0,gen_random_uuid(),'hold','Safety review');
 IF result->>'version' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Hold failed %',result; END IF;
 IF EXISTS(SELECT FROM fulfillment.location_sessions WHERE order_id=target)
 OR EXISTS(SELECT FROM fulfillment.live_locations WHERE order_id=target)
 OR EXISTS(SELECT FROM fulfillment.read_live_location(customer,target))
 OR fulfillment.start_live_location(captain,target,session_key)<>409
 OR fulfillment.write_live_location(captain,target,session_key,12,44)<>409
 THEN RAISE EXCEPTION 'Hold failed to stop location'; END IF;
 BEGIN
  UPDATE fulfillment.deliveries SET stage='picked_up',handoff_code='123456' WHERE order_id=target;
  RAISE EXCEPTION 'Pickup bypassed safety hold';
 EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END;
 SELECT id INTO STRICT hold_id FROM commerce.order_safety_commands WHERE order_id=target AND version=1;
 result:=support.resolve_order_safety(operator,hold_id,gen_random_uuid(),'Reviewed');
 IF result->>'state' IS DISTINCT FROM 'resolved' THEN RAISE EXCEPTION 'Review failed %',result; END IF;
 result:=commerce.command_order_safety(operator,target,1,gen_random_uuid(),'release','Clearance');
 IF result->>'version' IS DISTINCT FROM '2'
 OR fulfillment.start_live_location(captain,target,session_key)<>409
 OR fulfillment.write_live_location(captain,target,session_key,12,44)<>404
 OR EXISTS(SELECT FROM fulfillment.read_live_location(customer,target))
 OR fulfillment.start_live_location(captain,target,fresh_key)<>200
 OR fulfillment.write_live_location(captain,target,fresh_key,12,44)<>200
 THEN RAISE EXCEPTION 'Released location failed %',result; END IF;
END $test$;
ROLLBACK;
