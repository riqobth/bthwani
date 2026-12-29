-- Run after checkout_saleable_verify.sql in the isolated database.
BEGIN;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 other uuid:='00000000-0000-4000-8000-000000902002';
 target bigint; result jsonb; policy jsonb; first_hash text:=repeat('a',64); second_hash text:=repeat('b',64);
BEGIN
 UPDATE merchants.store_availability SET delivery_enabled=true,platform_delivery_enabled=true WHERE store_id=902002;
 policy:=merchants.checkout_delivery_thresholds(902002);
 IF commerce.save_checkout_attempt(customer,'00000000-0000-4000-8000-000000009470',
  jsonb_build_object('requestId','00000000-0000-4000-8000-000000009470','storeId',902002,
   'deliveryThresholdReview',jsonb_build_object('version',policy->'version','platformVersion',policy->'platformVersion')))<>1
 THEN RAISE EXCEPTION 'Checkout review failed'; END IF;
 target:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000009470',ARRAY[902002::bigint],ARRAY[1],
  'delivery',902002,'Address','Recipient','bthwani',NULL,NULL,NULL,'wallet',false);
 IF target<=0 THEN RAISE EXCEPTION 'Checkout failed %',target; END IF;
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(other,902002) ON CONFLICT DO NOTHING;
 IF commerce.read_delivery_tracking(other,target)<>'404'::jsonb
  OR commerce.change_delivery_tracking(other,target,0,first_hash)<>'404'::jsonb
  OR commerce.change_delivery_tracking(customer,target,0,first_hash)<>'409'::jsonb
  OR commerce.public_delivery_tracking(first_hash)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unauthorized or premature sharing'; END IF;
 INSERT INTO identity.people(id) VALUES(929010) ON CONFLICT DO NOTHING;
 -- Set up the delivery stage without changing financial or custody records.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='ready' WHERE id=target;
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(target,929010,'authorized');
 PERFORM set_config('session_replication_role','origin',true);
 result:=commerce.change_delivery_tracking(customer,target,0,first_hash);
 IF result->>'version' IS DISTINCT FROM '1' OR result->>'active' IS DISTINCT FROM 'true'
  OR commerce.change_delivery_tracking(customer,target,0,first_hash)<>result
  OR commerce.change_delivery_tracking(customer,target,0,second_hash)<>'409'::jsonb
  OR commerce.read_delivery_tracking(customer,target)<>result
 THEN RAISE EXCEPTION 'Creation, replay or version failed %',result; END IF;
 result:=commerce.public_delivery_tracking(first_hash);
 IF result->>'stage' IS DISTINCT FROM 'assigned' OR (SELECT count(*) FROM jsonb_object_keys(result))<>2
 THEN RAISE EXCEPTION 'Public projection leaked or failed %',result; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE fulfillment.deliveries SET stage='picked_up',handoff_code='123456' WHERE order_id=target;
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.public_delivery_tracking(first_hash)->>'stage' IS DISTINCT FROM 'in_transit'
 THEN RAISE EXCEPTION 'Delivery stage did not update'; END IF;
 result:=commerce.change_delivery_tracking(customer,target,1,second_hash);
 IF result->>'version' IS DISTINCT FROM '2' OR commerce.public_delivery_tracking(first_hash)<>'404'::jsonb
  OR commerce.public_delivery_tracking(second_hash)->>'stage' IS DISTINCT FROM 'in_transit'
  OR commerce.change_delivery_tracking(customer,target,1,NULL)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Replacement did not invalidate previous link'; END IF;
 result:=commerce.change_delivery_tracking(customer,target,2,NULL);
 IF result->>'version' IS DISTINCT FROM '3' OR result->>'active' IS DISTINCT FROM 'false'
  OR commerce.change_delivery_tracking(customer,target,2,NULL)<>result
  OR commerce.public_delivery_tracking(second_hash)<>'404'::jsonb
  OR commerce.change_delivery_tracking(customer,target,3,first_hash)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Revocation or token reuse failed'; END IF;
 result:=commerce.change_delivery_tracking(customer,target,3,repeat('c',64));
 UPDATE commerce.delivery_tracking_links SET expires_at=clock_timestamp()-interval '1 second' WHERE order_id=target;
 IF commerce.public_delivery_tracking(repeat('c',64))<>'404'::jsonb
  OR commerce.read_delivery_tracking(customer,target)->>'active' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Expired link remained available'; END IF;
END $test$;
ROLLBACK;
