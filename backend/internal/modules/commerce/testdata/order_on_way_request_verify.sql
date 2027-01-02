-- Run after checkout_saleable_verify.sql. All synthetic changes are rolled back.
BEGIN;
UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
 WHERE root_stock_id='00000000-0000-4000-8000-000000902006';
UPDATE merchants.store_availability SET delivery_enabled=true,platform_delivery_enabled=true WHERE store_id=902002;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 outsider uuid:='00000000-0000-4000-8000-000000902003';
 captain uuid:='00000000-0000-4000-8000-000000929011';
 key uuid:=gen_random_uuid(); reviewed jsonb; target bigint;
BEGIN
 reviewed:=jsonb_build_object('requestId',key,'storeId',902002,'onTheWayRequest','أخبرني عند الوصول');
 IF commerce.save_checkout_attempt(customer,key,reviewed)<>1 THEN RAISE EXCEPTION 'Review failed'; END IF;
 target:=commerce.create_order_with_tender(customer,902002,key,ARRAY[902002::bigint],ARRAY[1],
  'delivery',902002,'Address','Recipient','bthwani',NULL,NULL,NULL,'wallet',false);
 IF target<=0 THEN RAISE EXCEPTION 'Order creation failed %',target; END IF;
 IF commerce.bind_order_on_way_request(outsider,target,key,reviewed)<>-1
  OR commerce.bind_order_on_way_request(customer,target,key,jsonb_set(reviewed,'{onTheWayRequest}','" نص"'))<>-2
  OR commerce.bind_order_on_way_request(customer,target,key,jsonb_set(reviewed,'{onTheWayRequest}','"Changed"'))<>-1
  OR commerce.bind_order_on_way_request(customer,target,key,reviewed)<>1
  OR commerce.bind_order_on_way_request(customer,target,key,reviewed)<>1
  OR commerce.bind_order_on_way_request(customer,target,key,reviewed-'onTheWayRequest')<>-1
 THEN RAISE EXCEPTION 'Binding, validation or replay failed'; END IF;
 IF (SELECT request_text FROM commerce.customer_on_way_requests WHERE provider_subject=customer AND order_id=target)
   IS DISTINCT FROM 'أخبرني عند الوصول'
  OR EXISTS(SELECT FROM commerce.customer_on_way_requests WHERE provider_subject=outsider AND order_id=target)
 THEN RAISE EXCEPTION 'Customer scope failed'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO identity.people(id) VALUES(929011);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(captain,929011);
 INSERT INTO fulfillment.captains(person_id,active) VALUES(929011,true);
 INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at) VALUES(target,'offered',clock_timestamp()+interval '1 minute');
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.captain_on_way_request(captain,target) IS NOT NULL THEN RAISE EXCEPTION 'Offer leaked request'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE fulfillment.deliveries SET stage='assigned',captain_id=929011,offer_expires_at=NULL WHERE order_id=target;
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.captain_on_way_request(captain,target) IS DISTINCT FROM 'أخبرني عند الوصول'
  OR commerce.captain_on_way_request(outsider,target) IS NOT NULL
 THEN RAISE EXCEPTION 'Captain scope failed'; END IF;
 BEGIN
  UPDATE commerce.order_on_way_requests SET request_text='Changed' WHERE order_id=target;
  RAISE EXCEPTION 'Request was mutable';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO commerce.order_safety_commands(order_id,version,request_id,actor_id,action,reason,order_revision)
 VALUES(target,1,gen_random_uuid(),902003,'hold','Synthetic safety review',1);
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.captain_on_way_request(captain,target) IS NOT NULL THEN RAISE EXCEPTION 'Safety hold leaked request'; END IF;
END;
$test$;
ROLLBACK;
