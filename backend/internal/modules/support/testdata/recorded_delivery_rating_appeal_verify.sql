-- Verify delivery rating ownership, original score and replay.
BEGIN;
DO $$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000919101';
 captain uuid:='00000000-0000-4000-8000-000000919102';
 other uuid:='00000000-0000-4000-8000-000000919103';
 request uuid:='10000000-0000-4000-8000-000000919101';
 result jsonb; replay jsonb;
BEGIN
 INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES(919101),(919102),(919103);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
  (customer,919101),(captain,919102),(other,919103);
 INSERT INTO fulfillment.captains(person_id,active,availability_revision) VALUES(919102,true,1),(919103,true,1);
 -- Minimal historical delivery snapshot for this isolated test.
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method,
  delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name,delivery_source)
 OVERRIDING SYSTEM VALUE VALUES(919111,gen_random_uuid(),919101,919101,'completed','YER',100,'delivery',
  919101,'City','Area','Address','Recipient','bthwani');
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(919111,919102,'delivered');
 INSERT INTO fulfillment.events(order_id,revision,actor_id,action) VALUES(919111,1,919102,'receive');
 INSERT INTO discovery.delivery_ratings(order_id,captain_id,customer_id,score) VALUES(919111,919102,919101,4);
 PERFORM set_config('session_replication_role','origin',true);
 IF support.submit_captain_appeal(other,gen_random_uuid(),'rating','delivery-rating:919111',
  'تقييم التوصيل #919111: 4/5','سبب الاعتراض') IS DISTINCT FROM '404'::jsonb
 THEN RAISE EXCEPTION 'Foreign delivery rating exposed'; END IF;
 IF support.submit_captain_appeal(captain,gen_random_uuid(),'rating','delivery-rating:919111',
  'تقييم التوصيل #919111: 1/5','سبب الاعتراض') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Forged delivery score accepted'; END IF;
 IF support.submit_captain_appeal(captain,gen_random_uuid(),'decision','delivery-rating:919111',
  'تقييم التوصيل #919111: 4/5','سبب الاعتراض') IS DISTINCT FROM '400'::jsonb
 THEN RAISE EXCEPTION 'Invalid target type accepted'; END IF;
 result:=support.submit_captain_appeal(captain,request,'rating','delivery-rating:919111',
  'تقييم التوصيل #919111: 4/5','سبب الاعتراض');
 IF result->>'id' IS NULL OR result->>'originalDecision' IS DISTINCT FROM 'تقييم التوصيل #919111: 4/5'
 THEN RAISE EXCEPTION 'Delivery appeal failed: %',result; END IF;
 IF discovery.order_delivery_rating(customer,919111,5,1)->>'score' IS DISTINCT FROM '5'
 THEN RAISE EXCEPTION 'Customer rating edit failed'; END IF;
 replay:=support.submit_captain_appeal(captain,request,'rating','delivery-rating:919111',
  'تقييم التوصيل #919111: 4/5','سبب الاعتراض');
 IF replay IS DISTINCT FROM result THEN RAISE EXCEPTION 'Original appeal replay changed'; END IF;
 IF support.submit_captain_appeal(captain,gen_random_uuid(),'rating','delivery-rating:919111',
  'تقييم التوصيل #919111: 4/5','سبب آخر') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Stale score accepted'; END IF;
 IF support.submit_captain_appeal(captain,gen_random_uuid(),'rating','delivery-rating:919111',
  'تقييم التوصيل #919111: 5/5','سبب آخر') IS DISTINCT FROM '409'::jsonb
 THEN RAISE EXCEPTION 'Duplicate active appeal accepted'; END IF;
END $$;
ROLLBACK;
