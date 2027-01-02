-- Disposable coverage for the shared request, capacity and decision lifecycle.
BEGIN;
INSERT INTO identity.people(id) VALUES (900000000001),(900000000002),(900000000003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000987601',900000000001),
 ('00000000-0000-4000-8000-000000987602',900000000002),
 ('00000000-0000-4000-8000-000000987603',900000000003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (900000000001,900000000001,'active');
INSERT INTO merchants.stores(id,name) VALUES (900000000001,'Synthetic reservation Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (900000000001,900000000001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (900000000001,900000000001);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (900000000001,'00000000-0000-4000-8000-000000987601','Synthetic reservation Store','صنعاء','عنوان تجريبي','published',clock_timestamp());
INSERT INTO merchants.discovery_categories(id,name_ar,destination,icon,sort_order,active,parent_id) OVERRIDING SYSTEM VALUE
VALUES (900000000010,'خدمات الإقامة','reservations','tag',9900,true,NULL),
 (900000000011,'الإقامة','reservations','home',9901,true,900000000010);
INSERT INTO merchants.store_reservation_categories(store_id,category_id) VALUES (900000000001,900000000011);

SET ROLE scope_runtime;
DO $test$
DECLARE
 owner_subject uuid:='00000000-0000-4000-8000-000000987601';
 customer_subject uuid:='00000000-0000-4000-8000-000000987602';
 other_subject uuid:='00000000-0000-4000-8000-000000987603';
 store_key bigint:=900000000001; category_key bigint:=900000000011;
 offer_command uuid:=gen_random_uuid(); offer_body jsonb; offer_result jsonb; offer_id bigint;
 first_command uuid:=gen_random_uuid(); second_command uuid:=gen_random_uuid(); third_command uuid:=gen_random_uuid();
 first_body jsonb; second_body jsonb; third_body jsonb;
 first_result jsonb; second_result jsonb; third_result jsonb; replay jsonb; decision jsonb;
 workspace jsonb; customer_page jsonb; other_page jsonb; terminal jsonb; offer_row jsonb;
 availability jsonb; block_result jsonb; block_command uuid:=gen_random_uuid(); remove_command uuid:=gen_random_uuid();
 update_command uuid:=gen_random_uuid(); update_body jsonb; appointment_command uuid:=gen_random_uuid(); appointment_body jsonb;
 appointment_offer jsonb; appointment_id bigint; appointment_start text;
 transition_command uuid;
 start_day date:=current_date+30; end_day date:=current_date+31; r jsonb; remaining integer;
BEGIN
 -- Missing and JSON-null fields must never authorize a mutation.
 IF reservations.decide_store_reservation(owner_subject,store_key,1,first_command,
    jsonb_build_object('requestId',first_command::text,'expectedRevision','1','action',NULL,'reason',NULL)) IS DISTINCT FROM '400'::jsonb OR
    reservations.decide_store_reservation(owner_subject,store_key,1,first_command,
    jsonb_build_object('requestId',first_command::text,'action','cancel','reason',NULL)) IS DISTINCT FROM '400'::jsonb OR
    reservations.create_reservation(customer_subject,first_command,
    jsonb_build_object('requestId',first_command::text,'offerId','1','expectedOfferRevision','1','mode','date_range',
      'quantity',1,'contactName','Test','phone','+967771234567','contactConsentVersion',NULL)) IS DISTINCT FROM '400'::jsonb THEN
   RAISE EXCEPTION 'Missing reservation input was accepted';
 END IF;
 IF reservations.store_workspace(other_subject,store_key,0) IS NOT NULL OR
    reservations.store_workspace(owner_subject,store_key,0)->>'eligible'<>'true' THEN
  RAISE EXCEPTION 'Store workspace authorization or eligibility failed';
 END IF;
 offer_body:=jsonb_build_object('requestId',offer_command,'title','إقامة اختبار','description','عرض تجريبي',
  'terms','الشروط المسجلة','categoryId',category_key,'mode','date_range','appointmentDurationMinutes',NULL,
  'priceUnit','day','unitPriceMinor',1000,'currency','YER','capacity',2,'state','published');
 offer_result:=reservations.create_offer(owner_subject,store_key,offer_command,offer_body);
 IF offer_result->>'state'<>'published' OR offer_result->>'capacity'<>'2' OR offer_result->>'revision'<>'1' THEN
  RAISE EXCEPTION 'Offer creation failed: %',offer_result;
 END IF;
 offer_id:=(offer_result->>'id')::bigint;
 IF reservations.create_offer(other_subject,store_key,offer_command,offer_body) IS NOT NULL THEN
  RAISE EXCEPTION 'Unauthorized Store created an offer';
 END IF;
 IF position('contactPhone' IN reservations.public_offer_detail(offer_id)::text)>0 THEN
  RAISE EXCEPTION 'Public offer detail exposed contact data';
 END IF;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(reservations.public_offer_page(0,NULL,NULL,NULL,NULL,NULL)) x WHERE (x->>'id')::bigint=offer_id) THEN
  RAISE EXCEPTION 'Public offer was missing';
 END IF;
 IF jsonb_array_length(reservations.public_offer_page(0,900000000010,NULL,NULL,NULL,NULL))<>1 OR
    jsonb_array_length(reservations.public_offer_page(0,900000000011,NULL,NULL,NULL,NULL))<>1 THEN
  RAISE EXCEPTION 'Parent/child category filters did not return eligible offer rows';
 END IF;
 IF jsonb_array_length(reservations.public_offer_page(0,NULL,NULL,NULL,NULL,'إقامة اختبار'))<>1 OR
    jsonb_array_length(reservations.public_offer_page(0,NULL,NULL,NULL,NULL,'لا يوجد'))<>0 THEN
  RAISE EXCEPTION 'Direct reservation offer search returned incorrect rows';
 END IF;

 first_body:=jsonb_build_object('requestId',first_command,'offerId',offer_id,'expectedOfferRevision','1','mode','date_range',
  'startDate',start_day::text,'endDate',end_day::text,'startLocal',NULL,'quantity',1,'contactName','عميل اختبار',
  'phone','+967711111111','contactConsentVersion','reservation-contact-v1');
 second_body:=jsonb_set(first_body,'{requestId}',to_jsonb(second_command::text));
 third_body:=jsonb_set(first_body,'{requestId}',to_jsonb(third_command::text));
 first_result:=reservations.create_reservation(customer_subject,first_command,first_body);
 replay:=reservations.create_reservation(customer_subject,first_command,first_body);
 second_result:=reservations.create_reservation(customer_subject,second_command,second_body);
 third_result:=reservations.create_reservation(customer_subject,third_command,third_body);
 IF first_result IS DISTINCT FROM replay OR first_result->>'state'<>'requested' OR
    second_result->>'state'<>'requested' OR third_result->>'state'<>'requested' OR
    first_result->>'storeName'<>'Synthetic reservation Store' OR first_result->>'offerTitle'<>'إقامة اختبار' THEN
  RAISE EXCEPTION 'Customer request or exact replay failed';
 END IF;
 IF reservations.create_reservation(customer_subject,first_command,jsonb_set(first_body,'{quantity}','2'::jsonb))<>'409'::jsonb THEN
  RAISE EXCEPTION 'Reused command identity accepted a different payload';
 END IF;
 availability:=reservations.public_offer_availability(offer_id,'date_range',start_day::text,end_day::text,NULL,2);
 IF availability->>'available'<>'true' OR availability->>'remaining'<>'2' THEN
  RAISE EXCEPTION 'Requests reserved capacity before merchant confirmation: %',availability;
 END IF;
 IF first_result ? 'paymentId' OR first_result ? 'depositMinor' OR first_result ? 'orderId' THEN
  RAISE EXCEPTION 'Reservation request created a payment or order field';
 END IF;

 transition_command:=gen_random_uuid();
 decision:=reservations.decide_store_reservation(owner_subject,store_key,(first_result->>'id')::bigint,transition_command,
  jsonb_build_object('requestId',transition_command,'expectedRevision','1','action','confirm','reason',''));
 -- The request id inside each transition is its own command identity.
 IF decision->>'state'<>'confirmed' THEN RAISE EXCEPTION 'First confirmation failed: %',decision; END IF;
 transition_command:=gen_random_uuid();
 decision:=reservations.decide_store_reservation(owner_subject,store_key,(second_result->>'id')::bigint,transition_command,
  jsonb_build_object('requestId',transition_command,'expectedRevision','1','action','confirm','reason',''));
 IF decision->>'state'<>'confirmed' THEN RAISE EXCEPTION 'Second confirmation failed: %',decision; END IF;
 transition_command:=gen_random_uuid();
 decision:=reservations.decide_store_reservation(owner_subject,store_key,(third_result->>'id')::bigint,transition_command,
  jsonb_build_object('requestId',transition_command,'expectedRevision','1','action','confirm','reason',''));
 IF decision<>'409'::jsonb THEN RAISE EXCEPTION 'Confirmation exceeded per-offer capacity: %',decision; END IF;
 transition_command:=gen_random_uuid();
 decision:=reservations.decide_store_reservation(owner_subject,store_key,(third_result->>'id')::bigint,transition_command,
  jsonb_build_object('requestId',transition_command,'expectedRevision','1','action','decline','reason','يتعذر تأكيد الموعد'));
 IF decision->>'state'<>'declined' THEN RAISE EXCEPTION 'Merchant decline failed: %',decision; END IF;

 customer_page:=reservations.customer_reservation_page(customer_subject,0);
 other_page:=reservations.customer_reservation_page(other_subject,0);
 workspace:=reservations.store_workspace(owner_subject,store_key,0);
 IF jsonb_array_length(customer_page->'items')<>3 OR jsonb_array_length(other_page->'items')<>0 OR
    jsonb_array_length(workspace->'reservations')<>3 THEN
  RAISE EXCEPTION 'Customer or Merchant history scope failed';
 END IF;
 IF customer_page->'items'->0->>'offerRevision'<>'1' THEN
  RAISE EXCEPTION 'Customer reservation readback omitted its accepted offer revision';
 END IF;
 SELECT item INTO terminal FROM jsonb_array_elements(workspace->'reservations') item WHERE item->>'id'=third_result->>'id';
 IF terminal->'contactPhone' IS DISTINCT FROM 'null'::jsonb OR terminal->'contactName' IS DISTINCT FROM 'null'::jsonb THEN
  RAISE EXCEPTION 'Terminal Merchant history did not redact customer contact as nullable fields';
 END IF;
 update_body:=jsonb_build_object('requestId',update_command,'expectedRevision','1','title','إقامة اختبار','description','عرض تجريبي',
  'terms','الشروط المسجلة','categoryId',category_key,'mode','date_range','appointmentDurationMinutes',NULL,
  'priceUnit','day','unitPriceMinor',1000,'currency','YER','capacity',1,'state','published');
 IF reservations.update_offer(owner_subject,store_key,offer_id,update_command,update_body)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Offer capacity reduced below confirmed reservations';
 END IF;

 transition_command:=gen_random_uuid();
 decision:=reservations.cancel_customer_reservation(customer_subject,(first_result->>'id')::bigint,transition_command,
  jsonb_build_object('requestId',transition_command,'expectedRevision','2'));
 IF decision->>'state'<>'cancelled' THEN RAISE EXCEPTION 'Customer cancellation failed: %',decision; END IF;
 availability:=reservations.public_offer_availability(offer_id,'date_range',start_day::text,end_day::text,NULL,2);
 IF availability->>'available'<>'false' OR availability->>'remaining'<>'1' THEN
  RAISE EXCEPTION 'Confirmed reservation cancellation did not release capacity: %',availability;
 END IF;

 workspace:=reservations.store_workspace(owner_subject,store_key,0);
 offer_row:=workspace->'offers'->0;
 availability:=reservations.public_offer_availability(offer_id,'date_range',(start_day+5)::text,(start_day+6)::text,NULL,1);
 block_result:=reservations.create_block(owner_subject,store_key,offer_id,block_command,jsonb_build_object(
  'requestId',block_command,'expectedAvailabilityRevision',offer_row->>'availabilityRevision',
  'startsAtUtc',availability->>'startsAtUtc','endsAtUtc',availability->>'endsAtUtc','quantity',2));
 IF block_result->>'active'<>'true' THEN RAISE EXCEPTION 'Per-offer block creation failed: %',block_result; END IF;
 availability:=reservations.public_offer_availability(offer_id,'date_range',(start_day+5)::text,(start_day+6)::text,NULL,1);
 IF availability->>'available'<>'false' THEN RAISE EXCEPTION 'Unavailable period ignored its block'; END IF;
 workspace:=reservations.store_workspace(owner_subject,store_key,0);
 offer_row:=workspace->'offers'->0;
 decision:=reservations.remove_block(owner_subject,store_key,offer_id,(block_result->>'id')::bigint,remove_command,
  jsonb_build_object('requestId',remove_command,'expectedRevision',block_result->>'revision',
   'expectedAvailabilityRevision',offer_row->>'availabilityRevision'));
 IF decision->>'active'<>'false' THEN RAISE EXCEPTION 'Per-offer block removal failed: %',decision; END IF;
 availability:=reservations.public_offer_availability(offer_id,'date_range',(start_day+5)::text,(start_day+6)::text,NULL,1);
 IF availability->>'available'<>'true' THEN RAISE EXCEPTION 'Removed block continued to consume capacity'; END IF;

 appointment_command:=gen_random_uuid();
 appointment_body:=jsonb_build_object('requestId',appointment_command,'title','موعد اختبار','description','',
  'terms','شروط الموعد','categoryId',category_key,'mode','appointment','appointmentDurationMinutes',60,
  'priceUnit','hour','unitPriceMinor',2500,'currency','YER','capacity',1,'state','published');
 appointment_offer:=reservations.create_offer(owner_subject,store_key,appointment_command,appointment_body);
 appointment_id:=(appointment_offer->>'id')::bigint;
 appointment_start:=to_char((current_date+40)::timestamp,'YYYY-MM-DD')||'T10:30';
 availability:=reservations.public_offer_availability(appointment_id,'appointment',NULL,NULL,appointment_start,1);
 IF availability->>'storeTimeZone'<>'Asia/Aden' OR availability->>'startsAtUtc'<>
    to_char(((current_date+40)::timestamp+time '10:30'-interval '3 hours'),'YYYY-MM-DD"T"HH24:MI:SS"Z"') THEN
  RAISE EXCEPTION 'Appointment did not resolve in Store local time: %',availability;
 END IF;
 appointment_body:=jsonb_build_object('requestId',gen_random_uuid(),'offerId',appointment_id,'expectedOfferRevision','1',
  'mode','appointment','startDate',NULL,'endDate',NULL,'startLocal',appointment_start,'quantity',1,
  'contactName','عميل اختبار','phone','+967711111111','contactConsentVersion','reservation-contact-v1');
 r:=reservations.create_reservation(customer_subject,(appointment_body->>'requestId')::uuid,appointment_body);
 IF r->>'mode'<>'appointment' OR r->>'state'<>'requested' THEN RAISE EXCEPTION 'Appointment request failed: %',r; END IF;
 update_body:=jsonb_build_object('requestId',gen_random_uuid(),'expectedRevision','1','title','موعد اختبار','description','',
  'terms','شروط محدثة','categoryId',category_key,'mode','appointment','appointmentDurationMinutes',60,
  'priceUnit','hour','unitPriceMinor',2500,'currency','YER','capacity',1,'state','published');
 offer_result:=reservations.update_offer(owner_subject,store_key,appointment_id,(update_body->>'requestId')::uuid,update_body);
 transition_command:=gen_random_uuid();
 decision:=reservations.decide_store_reservation(owner_subject,store_key,(r->>'id')::bigint,transition_command,
  jsonb_build_object('requestId',transition_command,'expectedRevision','1','action','confirm','reason',''));
 IF offer_result->>'revision'<>'2' OR decision<>'409'::jsonb THEN
  RAISE EXCEPTION 'Changed offer terms allowed a stale request to confirm: %, %',offer_result,decision;
 END IF;
END;
$test$;

RESET ROLE;
-- Verify past dates, active-first ordering, notifications attention, and booking-only isolation.
DO $extra$
DECLARE
 owner_subject uuid:='00000000-0000-4000-8000-000000987601';
 customer_subject uuid:='00000000-0000-4000-8000-000000987602';
 other_subject uuid:='00000000-0000-4000-8000-000000987603';
 store_key bigint:=900000000001; category_key bigint:=900000000011;
 past_offer_id bigint; past_availability jsonb; past_create jsonb; past_req_id bigint;
 past_body jsonb; past_cmd uuid:=gen_random_uuid();
 attention jsonb; ws jsonb; cp jsonb;
 booking_store bigint; booking_draft_cmd uuid:=gen_random_uuid();
 op_person bigint:=900000000004; op_subject uuid:='00000000-0000-4000-8000-000000987604';
 err_caught boolean:=false;
BEGIN
 SELECT id INTO past_offer_id FROM reservations.offers WHERE store_id=store_key AND mode='date_range' ORDER BY id LIMIT 1;
 past_availability:=reservations.public_offer_availability(past_offer_id,'date_range',(current_date-5)::text,(current_date-3)::text,NULL,1);
 IF past_availability->>'available'<>'false' OR past_availability->>'remaining'<>'0' THEN
  RAISE EXCEPTION 'Past date remained available: %',past_availability;
 END IF;
 past_body:=jsonb_build_object('requestId',past_cmd,'offerId',past_offer_id,'expectedOfferRevision','1','mode','date_range',
  'startDate',(current_date-5)::text,'endDate',(current_date-3)::text,'startLocal',NULL,'quantity',1,'contactName','عميل اختبار',
  'phone','+967711111111','contactConsentVersion','reservation-contact-v1');
 past_create:=reservations.create_reservation(customer_subject,past_cmd,past_body);
 IF past_create<>'409'::jsonb THEN
  RAISE EXCEPTION 'Past date reservation creation was accepted: %',past_create;
 END IF;

 -- Move an existing requested reservation into the past and confirm merchant cannot confirm it.
 INSERT INTO reservations.reservations(store_id,offer_id,customer_person_id,offer_revision,offer_title,store_name,category_id,mode,
  starts_at,ends_at,store_time_zone,quantity,price_unit,unit_price_minor,total_minor,currency,accepted_terms,contact_name,contact_phone,consent_version,state)
 VALUES(store_key,past_offer_id,900000000002,1,'إقامة اختبار','Synthetic reservation Store',category_key,'date_range',
  clock_timestamp()-interval '2 days',clock_timestamp()-interval '1 day','Asia/Aden',1,'day',1000,1000,'YER','الشروط','عميل','+967711111111','reservation-contact-v1','requested')
 RETURNING id INTO past_req_id;
 past_cmd:=gen_random_uuid();
 IF reservations.decide_store_reservation(owner_subject,store_key,past_req_id,past_cmd,
  jsonb_build_object('requestId',past_cmd,'expectedRevision','1','action','confirm','reason',''))<>'409'::jsonb THEN
  RAISE EXCEPTION 'Confirming a past reservation must return 409';
 END IF;

 -- Active-first ordering in SQL (requested -> confirmed -> declined -> cancelled)
 ws:=reservations.store_workspace(owner_subject,store_key,0);
 IF ws->'reservations'->0->>'state'<>'requested' THEN
  RAISE EXCEPTION 'Merchant workspace did not order requested first: %',ws->'reservations'->0->>'state';
 END IF;
 cp:=reservations.customer_reservation_page(customer_subject,0);
 IF cp->'items'->0->>'state'<>'requested' THEN
  RAISE EXCEPTION 'Customer reservation page did not order requested first: %',cp->'items'->0->>'state';
 END IF;

 -- notifications.reservation_attention excludes past requested rows and denies unauthorized callers
 attention:=notifications.reservation_attention(owner_subject,store_key);
 IF (attention->>'pendingCount')::int<>1 OR position('711111111' IN attention::text)>0 THEN
  RAISE EXCEPTION 'Reservation attention count or privacy check failed: %',attention;
 END IF;
 IF notifications.reservation_attention(other_subject,store_key)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Unauthorized actor read reservation attention';
 END IF;

 -- Booking-only store registration without any shopping category
 INSERT INTO identity.people(id) VALUES (op_person);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES (op_subject,op_person);
 INSERT INTO operators.operators(id,person_id,state) VALUES (op_person,op_person,'active');
 booking_store:=merchants.create_draft(owner_subject,booking_draft_cmd,'شاليه تسجيل مباشر');
 IF booking_store<=0 OR merchants.save_categorized_draft(owner_subject,booking_store,1,'شاليه تسجيل مباشر','صنعاء','عنوان تجريبي',category_key,'submitted')<>2
    OR merchants.review_submission(op_subject,booking_store,2,'publish','')<>3 THEN
  RAISE EXCEPTION 'Direct booking-only store registration failed';
 END IF;
 IF EXISTS(SELECT FROM merchants.discoverable_stores WHERE id=booking_store) THEN
  RAISE EXCEPTION 'Booking-only store leaked into shopping discoverable_stores';
 END IF;
 IF reservations.store_workspace(owner_subject,booking_store,0)->>'shoppingEnabled'<>'false' THEN
  RAISE EXCEPTION 'Booking-only store reported shoppingEnabled=true';
 END IF;
 BEGIN
  PERFORM merchants.require_store_order_eligibility(booking_store);
 EXCEPTION WHEN SQLSTATE 'BS001' THEN
  err_caught:=true;
 END;
 IF NOT err_caught THEN
  RAISE EXCEPTION 'Booking-only store was allowed for shopping order eligibility';
 END IF;

 -- Verify reservation event notifications and privacy (no customer phone exposed)
 attention:=notifications.reservation_event_history(owner_subject,store_key,NULL);
 IF jsonb_array_length(attention->'items')<1 OR position('711111111' IN attention::text)>0 THEN
  RAISE EXCEPTION 'Merchant reservation notifications missing or leaked phone: %',attention;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(attention->'items') x WHERE x->>'kind'='requested') THEN
  RAISE EXCEPTION 'Expected requested event in merchant reservation notifications: %',attention;
 END IF;
 IF notifications.reservation_event_history(other_subject,store_key,NULL)<>'404'::jsonb THEN
  RAISE EXCEPTION 'Unauthorized user read merchant reservation notifications';
 END IF;
 cp:=notifications.reservation_event_history(customer_subject,NULL,NULL);
 IF jsonb_array_length(cp->'items')<1 OR position('711111111' IN cp::text)>0 THEN
  RAISE EXCEPTION 'Customer reservation notifications missing or leaked phone: %',cp;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(cp->'items') x WHERE x->>'kind'='confirmed') THEN
  RAISE EXCEPTION 'Expected confirmed event in customer reservation notifications: %',cp;
 END IF;
 IF (notifications.read_reservation_event(customer_subject,NULL,(cp->'items'->0->>'id')::bigint)->>'read')<>'true' THEN
  RAISE EXCEPTION 'Customer could not mark reservation notification as read';
 END IF;
END;
$extra$;

UPDATE merchants.discovery_categories SET active=false WHERE id=900000000010;
RESET ROLE;
DO $inactive$
DECLARE public_rows jsonb; private_workspace jsonb; offer_key bigint;
BEGIN
 public_rows:=reservations.public_offer_page(0,NULL,NULL,NULL,NULL,NULL);
 SELECT id INTO offer_key FROM reservations.offers WHERE store_id=900000000001;
 private_workspace:=reservations.store_workspace('00000000-0000-4000-8000-000000987601',900000000001,0);
 IF EXISTS(SELECT FROM jsonb_array_elements(public_rows) x WHERE (x->>'id')::bigint=offer_key) OR
    reservations.store_is_eligible(900000000001) OR private_workspace->>'eligible'<>'false' OR
    reservations.public_offer_detail(offer_key) IS NOT NULL THEN
  RAISE EXCEPTION 'Inactive booking category remained eligible or public';
 END IF;
END;
$inactive$;
ROLLBACK;
