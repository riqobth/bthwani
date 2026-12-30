-- Exercise queue completion and retry scheduling with isolated synthetic rows.
BEGIN;
DO $$
DECLARE
 installation uuid := '00000000-0000-4000-8000-000000919201';
 lease uuid := '10000000-0000-4000-8000-000000919201';
 job bigint;
 due timestamptz;
BEGIN
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO notifications.android_devices(installation_id,person_id,role_name,token)
 VALUES(installation,919201,'customer','synthetic-token-919201');
 INSERT INTO notifications.order_push_queue(installation_id,message_id,attempts,lease_id,lease_until)
 VALUES(installation,919201,1,lease,clock_timestamp()+interval '2 minutes') RETURNING id INTO job;
 PERFORM notifications.finish_android(job,gen_random_uuid(),'synthetic-token-919201','retry',120);
 IF NOT EXISTS(SELECT 1 FROM notifications.order_push_queue WHERE id=job AND lease_id=lease)
 THEN RAISE EXCEPTION 'Stale lease changed job'; END IF;
 PERFORM notifications.finish_android(job,lease,'synthetic-token-919201','retry',120);
 SELECT available_at INTO due FROM notifications.order_push_queue WHERE id=job AND lease_id IS NULL;
 IF due IS NULL OR due < clock_timestamp()+interval '115 seconds' OR due > clock_timestamp()+interval '125 seconds'
 THEN RAISE EXCEPTION 'Retry delay not persisted'; END IF;
 UPDATE notifications.order_push_queue SET lease_id=lease,attempts=2 WHERE id=job;
 PERFORM notifications.finish_android(job,lease,'different-token','invalid',0);
 IF NOT EXISTS(SELECT 1 FROM notifications.order_push_queue WHERE id=job AND lease_id IS NULL)
 OR NOT EXISTS(SELECT 1 FROM notifications.android_devices WHERE installation_id=installation)
 THEN RAISE EXCEPTION 'Invalid old token removed current device or lost retry'; END IF;
 UPDATE notifications.order_push_queue SET lease_id=lease WHERE id=job;
 PERFORM notifications.finish_android(job,lease,'synthetic-token-919201','invalid',0);
 IF EXISTS(SELECT 1 FROM notifications.android_devices WHERE installation_id=installation)
 OR EXISTS(SELECT 1 FROM notifications.order_push_queue WHERE id=job)
 THEN RAISE EXCEPTION 'Invalid current token was not removed'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO notifications.android_devices(installation_id,person_id,role_name,token)
 VALUES(installation,919201,'customer','synthetic-token-919201');
 INSERT INTO notifications.order_push_queue(installation_id,message_id,attempts,lease_id,lease_until)
 VALUES(installation,919202,1,lease,clock_timestamp()+interval '2 minutes') RETURNING id INTO job;
 PERFORM notifications.finish_android(job,lease,'synthetic-token-919201','rejected',0);
 IF EXISTS(SELECT 1 FROM notifications.order_push_queue WHERE id=job)
 THEN RAISE EXCEPTION 'Rejected job retained'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO notifications.order_push_queue(installation_id,message_id,attempts,lease_id,lease_until)
 VALUES(installation,919203,5,lease,clock_timestamp()+interval '2 minutes') RETURNING id INTO job;
 PERFORM notifications.finish_android(job,lease,'synthetic-token-919201','retry',120);
 IF EXISTS(SELECT 1 FROM notifications.order_push_queue WHERE id=job)
 THEN RAISE EXCEPTION 'Exhausted job retained'; END IF;
 -- Authorization must be checked again after a recipient or lease changes.
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method,
  delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
 OVERRIDING SYSTEM VALUE VALUES(919211,gen_random_uuid(),919201,919201,'completed','YER',100,'delivery',
  919201,'City','Area','Address','Recipient','bthwani');
 INSERT INTO commerce.order_messages(id,order_id,sender_id,sender_role,request_id,body)
 OVERRIDING SYSTEM VALUE VALUES(919212,919211,919202,'merchant',gen_random_uuid(),'Synthetic');
 INSERT INTO notifications.order_push_queue(installation_id,message_id,attempts,lease_id,lease_until)
 VALUES(installation,919212,1,lease,clock_timestamp()+interval '2 minutes') RETURNING id INTO job;
 IF NOT notifications.authorize_android(job,lease,'synthetic-token-919201')
 OR notifications.authorize_android(job,gen_random_uuid(),'synthetic-token-919201')
 OR notifications.authorize_android(job,lease,'other-token')
 THEN RAISE EXCEPTION 'Push authorization failed'; END IF;
 UPDATE commerce.orders SET customer_person_id=919202 WHERE id=919211;
 IF notifications.authorize_android(job,lease,'synthetic-token-919201')
 THEN RAISE EXCEPTION 'Revoked recipient remained authorized'; END IF;
END $$;
ROLLBACK;
