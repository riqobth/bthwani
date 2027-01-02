-- Decision 160. All synthetic records are rolled back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (912001),(912002),(912003),(912004),(912005),(912006);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000912001',912001),
 ('00000000-0000-4000-8000-000000912002',912002),
 ('00000000-0000-4000-8000-000000912003',912003),
 ('00000000-0000-4000-8000-000000912004',912004),
 ('00000000-0000-4000-8000-000000912006',912006);
INSERT INTO merchants.merchants(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (912002,912002,'active');
INSERT INTO merchants.stores(id,name) OVERRIDING SYSTEM VALUE VALUES (912002,'Synthetic rescheduling store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (912002,912002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (912002,912002);
INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE VALUES (912001,'YE','City',true,1,912002);
INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) OVERRIDING SYSTEM VALUE VALUES (912001,912001,'Area',true,1,912002);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,revision,handover_method,delivery_source,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name)
 OVERRIDING SYSTEM VALUE VALUES
 (912101,'00000000-0000-4000-8000-000000912101',912001,912002,'ready','YER',1000,1,'delivery','bthwani',912001,'City','Area','Address','Customer'),
 (912102,'00000000-0000-4000-8000-000000912102',912001,912002,'ready','YER',1000,1,'delivery','bthwani',912001,'City','Area','Address','Customer'),
 (912103,'00000000-0000-4000-8000-000000912103',912001,912002,'ready','YER',1000,1,'delivery','bthwani',912001,'City','Area','Address','Customer');
INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES
 (912101,912003,'assigned'),(912102,912004,'assigned'),(912103,912006,'assigned');
INSERT INTO fulfillment.captains(person_id,active) VALUES (912003,true);
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000912001';
 merchant uuid:='00000000-0000-4000-8000-000000912002';
 captain uuid:='00000000-0000-4000-8000-000000912003';
 other uuid:='00000000-0000-4000-8000-000000912004';
 proposal uuid:='00000000-0000-4000-8000-000000912011';
 coord uuid:='00000000-0000-4000-8000-000000912012';
 decision uuid:='00000000-0000-4000-8000-000000912013';
 second uuid:='00000000-0000-4000-8000-000000912014';
 start_at timestamptz:=clock_timestamp()+interval '2 hours';
 end_at timestamptz:=start_at+interval '1 hour';
 r jsonb;
BEGIN
 IF commerce.customer_delivery_reschedule_pending(customer,912101)
 THEN RAISE EXCEPTION 'Unexpected pending proposal'; END IF;
 IF commerce.propose_order_delivery_reschedule(merchant,912002,912101,1,proposal,start_at,end_at,500,'Delay') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Unfunded fee must be rejected'; END IF;
 r:=commerce.propose_order_delivery_reschedule(merchant,912002,912101,1,proposal,start_at,end_at,0,'Delay');
 IF r->>'state' IS DISTINCT FROM 'pending' OR r->>'requiresDeliveryCoordination' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Proposal failed: %',r; END IF;
 IF NOT commerce.customer_delivery_reschedule_pending(customer,912101)
    OR commerce.customer_delivery_reschedule_pending(other,912101)
    OR commerce.customer_delivery_reschedule_pending(customer,912102)
 THEN RAISE EXCEPTION 'Pending proposal projection leaked or was missing'; END IF;
 IF commerce.coordinate_order_delivery_reschedule(merchant,912101,912002,proposal,1,coord,true,NULL) IS DISTINCT FROM '404'::jsonb
  OR commerce.coordinate_order_delivery_reschedule(other,912101,912002,proposal,1,coord,true,NULL) IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Only assigned captain may coordinate'; END IF;
 IF commerce.decide_order_delivery_reschedule(customer,912101,proposal,1,decision,true,false) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Customer accepted before coordination'; END IF;
 r:=commerce.coordinate_order_delivery_reschedule(captain,912101,912002,proposal,1,coord,true,'Available');
 IF r->>'deliveryCoordinated' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Coordination failed: %',r; END IF;
 IF commerce.coordinate_order_delivery_reschedule(captain,912101,912002,proposal,1,coord,true,'Changed') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Conflicting replay accepted'; END IF;
 IF commerce.coordinate_order_delivery_reschedule(captain,912101,912002,proposal,1,coord,true,'Available') IS DISTINCT FROM r
 THEN RAISE EXCEPTION 'Coordination replay changed'; END IF;
 r:=commerce.decide_order_delivery_reschedule(customer,912101,proposal,1,decision,true,false);
 IF r->>'state' IS DISTINCT FROM 'accepted' OR r->>'resultRevision' IS DISTINCT FROM '2'
 THEN RAISE EXCEPTION 'Acceptance failed: %',r; END IF;
 IF commerce.customer_delivery_reschedule_pending(customer,912101)
 THEN RAISE EXCEPTION 'Accepted proposal still pending'; END IF;
 IF NOT EXISTS (
   SELECT FROM fulfillment.captain_board b JOIN commerce.order_delivery_schedules s ON s.order_id=b.order_id
   WHERE b.provider_subject=captain AND b.order_id=912101
     AND b.delivery_window_start=start_at AND b.delivery_window_end=end_at
 ) THEN RAISE EXCEPTION 'Accepted window missing from Captain dispatch board'; END IF;
 IF commerce.decide_order_delivery_reschedule(customer,912101,proposal,1,decision,true,false) IS DISTINCT FROM r
 THEN RAISE EXCEPTION 'Decision replay changed'; END IF;
 IF NOT EXISTS(SELECT FROM commerce.order_delivery_schedules WHERE order_id=912101 AND revision=2 AND source_proposal_id=proposal)
 THEN RAISE EXCEPTION 'Schedule not persisted'; END IF;
 r:=commerce.propose_order_delivery_reschedule(merchant,912002,912102,1,second,start_at,end_at,0,'Delay');
 IF r->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Second proposal failed: %',r; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE fulfillment.deliveries SET captain_id=912005 WHERE order_id=912102;
 PERFORM set_config('session_replication_role','origin',true);
 IF commerce.decide_order_delivery_reschedule(customer,912102,second,1,'00000000-0000-4000-8000-000000912015',true,false) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Stale assignment accepted'; END IF;
 IF commerce.customer_delivery_reschedule_pending(customer,912102)
 THEN RAISE EXCEPTION 'Stale proposal still pending'; END IF;
END;
$test$;

-- Their window starts after this transaction begins, so transaction time cannot detect expiry.
INSERT INTO commerce.order_delivery_reschedule_proposals(
 id, order_id, store_id, expected_revision, merchant_person_id, proposed_window_start,
 proposed_window_end, currency, delivery_stage, assigned_captain_id, reason, created_at
) VALUES
 ('00000000-0000-4000-8000-000000912021',912103,912002,1,912002,transaction_timestamp()+interval '1 microsecond',
  clock_timestamp()+interval '1 hour','YER','assigned',912006,'Expired after coordination',clock_timestamp()-interval '3 hours'),
 ('00000000-0000-4000-8000-000000912022',912103,912002,1,912002,transaction_timestamp()+interval '1 microsecond',
  clock_timestamp()+interval '1 hour','YER','assigned',912006,'Expired awaiting coordination',clock_timestamp()-interval '2 hours');
INSERT INTO commerce.order_delivery_reschedule_coordinations(
 proposal_id, request_id, actor_person_id, captain_id, delivery_stage, confirmed, coordinated_at
) VALUES (
 '00000000-0000-4000-8000-000000912021','00000000-0000-4000-8000-000000912023',912006,912006,
 'assigned',true,clock_timestamp()-interval '2 hours'
);

DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000912001';
 merchant uuid:='00000000-0000-4000-8000-000000912002';
 captain uuid:='00000000-0000-4000-8000-000000912006';
 elapsed uuid:='00000000-0000-4000-8000-000000912021';
 uncoordinated uuid:='00000000-0000-4000-8000-000000912022';
 old_coord uuid:='00000000-0000-4000-8000-000000912023';
 decision uuid:='00000000-0000-4000-8000-000000912024';
 replacement uuid:='00000000-0000-4000-8000-000000912025';
 new_coord uuid:='00000000-0000-4000-8000-000000912026';
 start_at timestamptz:=clock_timestamp()+interval '2 hours';
 end_at timestamptz:=start_at+interval '1 hour';
 r jsonb;
BEGIN
 IF commerce.decide_order_delivery_reschedule(customer,912103,elapsed,1,decision,true,false) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Customer accepted a window that had started'; END IF;
 IF commerce.decide_order_delivery_reschedule(customer,912103,elapsed,1,decision,false,false) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Customer rejected a window that had started'; END IF;
 IF (SELECT revision FROM commerce.orders WHERE id=912103) IS DISTINCT FROM 1
  OR EXISTS(SELECT FROM commerce.order_delivery_schedules WHERE order_id=912103)
  OR EXISTS(SELECT FROM commerce.order_delivery_reschedule_decisions WHERE proposal_id=elapsed)
 THEN RAISE EXCEPTION 'Elapsed proposal modified the order or decision evidence'; END IF;

 r:=commerce.read_order_delivery_reschedule(customer,912103,NULL);
 IF r->>'state' IS DISTINCT FROM 'stale' OR r->>'proposalId' IS DISTINCT FROM uncoordinated::text
 THEN RAISE EXCEPTION 'Elapsed proposal read is not stale: %',r; END IF;
 IF commerce.coordinate_order_delivery_reschedule(captain,912103,912002,uncoordinated,1,new_coord,true,NULL) IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Captain coordinated a window that had started'; END IF;
 r:=commerce.coordinate_order_delivery_reschedule(captain,912103,912002,elapsed,1,old_coord,true,NULL);
 IF r->>'state' IS DISTINCT FROM 'stale' OR r->>'deliveryCoordinated' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Earlier coordination could not be recovered: %',r; END IF;

 r:=commerce.propose_order_delivery_reschedule(merchant,912002,912103,1,replacement,start_at,end_at,0,'New future window');
 IF r->>'state' IS DISTINCT FROM 'pending'
 THEN RAISE EXCEPTION 'Elapsed proposal blocked a future replacement: %',r; END IF;
 r:=commerce.coordinate_order_delivery_reschedule(captain,912103,912002,replacement,1,new_coord,true,NULL);
 IF r->>'deliveryCoordinated' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Replacement coordination failed: %',r; END IF;
 r:=commerce.decide_order_delivery_reschedule(customer,912103,replacement,1,decision,true,false);
 IF r->>'state' IS DISTINCT FROM 'accepted' OR r->>'resultRevision' IS DISTINCT FROM '2'
  OR NOT EXISTS(SELECT FROM commerce.order_delivery_schedules WHERE order_id=912103 AND source_proposal_id=replacement)
 THEN RAISE EXCEPTION 'Replacement acceptance did not persist: %',r; END IF;
END;
$test$;

-- Model a previously accepted schedule after its window starts without sleeping.
SET LOCAL session_replication_role=replica;
UPDATE commerce.order_delivery_reschedule_proposals
SET proposed_window_start=transaction_timestamp()-interval '1 hour', proposed_window_end=transaction_timestamp()
WHERE id='00000000-0000-4000-8000-000000912011';
UPDATE commerce.order_delivery_schedules
SET window_start=transaction_timestamp()-interval '1 hour', window_end=transaction_timestamp()
WHERE order_id=912101;
SET LOCAL session_replication_role=origin;

DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000912001';
 proposal uuid:='00000000-0000-4000-8000-000000912011';
 decision uuid:='00000000-0000-4000-8000-000000912013';
 r jsonb;
BEGIN
 r:=commerce.read_order_delivery_reschedule(customer,912101,NULL);
 IF r->>'state' IS DISTINCT FROM 'accepted' OR r->>'resultRevision' IS DISTINCT FROM '2'
 THEN RAISE EXCEPTION 'Historical accepted decision was invalidated after the window started: %',r; END IF;
 IF commerce.decide_order_delivery_reschedule(customer,912101,proposal,1,decision,true,false) IS DISTINCT FROM r
 THEN RAISE EXCEPTION 'Historical accepted decision replay changed after the window started'; END IF;
END;
$test$;
ROLLBACK;
