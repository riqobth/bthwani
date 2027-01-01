BEGIN;
INSERT INTO identity.people(id) VALUES (900000000001),(900000000004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000987601',900000000001),
 ('00000000-0000-4000-8000-000000987604',900000000004);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (900000000001,900000000001,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (900000000004,900000000004,'active');
INSERT INTO merchants.stores(id,name) VALUES (900000000001,'اختبار متجر الحجز');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (900000000001,900000000001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (900000000001,900000000001);
INSERT INTO merchants.discovery_categories(id,name_ar,destination,icon,sort_order,active,parent_id) OVERRIDING SYSTEM VALUE
VALUES (900000000010,'خدمات الحجز','reservations','tag',9900,true,NULL);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at,category_id)
VALUES (900000000001,'00000000-0000-4000-8000-000000987601','اختبار متجر الحجز','مدينة اختبار','عنوان اختبار','published',clock_timestamp(),900000000010);

SET ROLE scope_runtime;
DO $test$
DECLARE
 operator_subject uuid:='00000000-0000-4000-8000-000000987604';
 merchant_subject uuid:='00000000-0000-4000-8000-000000987601';
 offer_request uuid:='00000000-0000-4000-8000-000000987611';
 banner_request uuid:='00000000-0000-4000-8000-000000987612';
 offer_result jsonb; offer_id bigint; created jsonb; replay jsonb; banners jsonb; detail jsonb;
 reservation_banner_id bigint; image_data bytea:=decode('ffd8ffe000104a46494600010100000100010000ffd9','hex'); image_digest text; image_result jsonb; publish_result jsonb;
 first_offer bigint; second_offer bigint; discovery_id bigint; before_discovery jsonb; after_discovery jsonb;
BEGIN
 IF NOT content.valid_banner_destination('discovery','{"kind":"market"}'::jsonb) OR
  content.valid_banner_destination('reservations','{"kind":"market"}'::jsonb) OR
  content.valid_banner_destination('discovery','{"kind":"market","storeId":1}'::jsonb) THEN
  RAISE EXCEPTION 'Market banner destination validation failed';
 END IF;
 offer_result:=reservations.create_offer(merchant_subject,900000000001,offer_request,
  jsonb_build_object('requestId',offer_request,'title','عرض حجز للافتة','description','وصف اختبار','terms','شروط اختبار',
   'categoryId',900000000010,'mode','date_range','appointmentDurationMinutes',NULL,'priceUnit','day',
   'unitPriceMinor',1000,'currency','YER','capacity',2,'state','published'));
 offer_id:=(offer_result->>'id')::bigint;
 IF offer_result->>'state'<>'published' OR NOT reservations.public_banner_offer_eligible(900000000001,offer_id) THEN
  RAISE EXCEPTION 'Reservation-owned offer eligibility seam failed: %',offer_result;
 END IF;

 created:=content.operator_create_banner(operator_subject,banner_request,'reservations','خدمة الحجز','وصف','احجز',
  jsonb_build_object('kind','reservation_offer','storeId',900000000001,'offerId',offer_id),'accent','draft',10);
 IF created->>'outcome'<>'created' OR created->'banner'->>'placement'<>'reservations' OR
  created->'banner'->'destination'->>'kind'<>'reservation_offer' THEN
  RAISE EXCEPTION 'Reservation placement creation failed: %',created;
 END IF;
 reservation_banner_id:=(created->'banner'->>'id')::bigint;
 replay:=content.operator_create_banner(operator_subject,banner_request,'reservations','خدمة الحجز','وصف','احجز',
  jsonb_build_object('kind','reservation_offer','storeId',900000000001,'offerId',offer_id),'accent','draft',10);
 IF replay->>'outcome'<>'replayed' OR replay->'banner'->>'id' IS DISTINCT FROM created->'banner'->>'id' OR
  content.operator_create_banner(operator_subject,banner_request,'reservations','محتوى مختلف','وصف','احجز',
   jsonb_build_object('kind','reservation_offer','storeId',900000000001,'offerId',offer_id),'accent','draft',10)<>'409'::jsonb THEN
  RAISE EXCEPTION 'Banner request replay or request identity conflict failed: %, %',created,replay;
 END IF;

 created:=content.operator_create_banner(operator_subject,'00000000-0000-4000-8000-000000987613','discovery',
  'اكتشف الحجوزات','','عرض الحجوزات',jsonb_build_object('kind','reservations'),'info','published',11);
 IF created->'banner'->>'placement'<>'discovery' OR created->'banner'->'destination'->>'kind'<>'reservations' THEN
  RAISE EXCEPTION 'Discovery placement was not preserved independently from destination: %',created;
 END IF;
 BEGIN
  PERFORM content.operator_create_banner(operator_subject,'00000000-0000-4000-8000-000000987614','reservations',
   'وجهة غير مسموحة','','عرض',jsonb_build_object('kind','browse'),'info','draft',12);
  RAISE EXCEPTION 'Placement destination matrix accepted discovery-only target in reservations';
 EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
 END;

 IF NOT content.valid_banner_destination('discovery_offers',jsonb_build_object('kind','store','storeId',900000000001)) OR
  content.valid_banner_destination('discovery_offers',jsonb_build_object('kind','browse')) OR
  content.valid_banner_destination('discovery_offers',jsonb_build_object('kind','store','storeId',900000000001,'offerId',offer_id)) THEN
  RAISE EXCEPTION 'Offer placement destination validation failed';
 END IF;
 created:=content.operator_create_banner(operator_subject,'00000000-0000-4000-8000-000000987615','discovery_offers',
  'عرض متجر','','',jsonb_build_object('kind','store','storeId',900000000001),'highlight','draft',1);
 IF created->>'outcome'<>'created' OR created->'banner'->>'placement'<>'discovery_offers' OR
  jsonb_array_length(content.list_published_banners('discovery_offers'))<>0 THEN
  RAISE EXCEPTION 'Offer placement draft isolation failed: %',created;
 END IF;
 first_offer:=(content.operator_create_banner(operator_subject,'00000000-0000-4000-8000-000000987616','discovery_offers',
  'عرض أول','','',jsonb_build_object('kind','store','storeId',900000000001),'highlight','draft',9000)->'banner'->>'id')::bigint;
 second_offer:=(content.operator_create_banner(operator_subject,'00000000-0000-4000-8000-000000987617','discovery_offers',
  'عرض ثان','','',jsonb_build_object('kind','store','storeId',900000000001),'highlight','draft',9000)->'banner'->>'id')::bigint;
 discovery_id:=(content.operator_create_banner(operator_subject,'00000000-0000-4000-8000-000000987618','discovery',
  'إعلان مستقل','','',jsonb_build_object('kind','browse'),'info','draft',9000)->'banner'->>'id')::bigint;
 SELECT item INTO before_discovery FROM jsonb_array_elements(content.operator_list_banners()) item
  WHERE (item->>'id')::bigint=discovery_id;
 BEGIN
  PERFORM content.move_operator_banner(first_offer,1,discovery_id,1,'up');
  RAISE EXCEPTION 'Cross-placement move was accepted';
 EXCEPTION WHEN SQLSTATE '40001' THEN NULL;
 END;
 banners:=content.move_operator_banner(first_offer,1,second_offer,1,'up');
 SELECT item INTO after_discovery FROM jsonb_array_elements(banners) item WHERE (item->>'id')::bigint=discovery_id;
 IF before_discovery IS NULL OR before_discovery IS DISTINCT FROM after_discovery OR
  (SELECT ordinality FROM jsonb_array_elements(banners) WITH ORDINALITY WHERE (value->>'id')::bigint=first_offer)>=
  (SELECT ordinality FROM jsonb_array_elements(banners) WITH ORDINALITY WHERE (value->>'id')::bigint=second_offer) THEN
  RAISE EXCEPTION 'Placement-local order or isolation failed';
 END IF;

 banners:=content.list_published_banners('reservations');
 IF jsonb_array_length(banners)<>0 OR
  jsonb_array_length(content.list_published_banners('discovery'))<>1 THEN
  RAISE EXCEPTION 'Draft banner visibility or discovery placement isolation failed: %, %',banners,content.list_published_banners('discovery');
 END IF;
 image_digest:=encode(sha256(image_data),'hex');
 image_result:=content.set_operator_banner_image(reservation_banner_id,1,image_data,'صورة العرض','حقوق اصطناعية',operator_subject);
 IF image_result->>'id' IS DISTINCT FROM reservation_banner_id::text OR image_result->>'revision'<>'2' THEN
  RAISE EXCEPTION 'Owner-mediated image upload failed: %',image_result;
 END IF;
 publish_result:=content.operator_update_banner(reservation_banner_id,2,'reservations','خدمة الحجز','وصف','احجز',
  jsonb_build_object('kind','reservation_offer','storeId',900000000001,'offerId',offer_id),'accent','published',10);
 IF publish_result->>'outcome'<>'updated' OR publish_result->'banner'->>'status'<>'published' THEN
  RAISE EXCEPTION 'Reservation banner publication failed: %',publish_result;
 END IF;
 banners:=content.list_published_banners('reservations');
 IF jsonb_array_length(banners)<>1 OR (banners->0->>'id')::bigint<>reservation_banner_id THEN
  RAISE EXCEPTION 'Published banner was missing from its own placement: %',banners;
 END IF;
 detail:=content.public_banner_page(0,'reservations');
 IF jsonb_array_length(detail)<>1 OR detail->0->'destination'->>'offerId'<>offer_id::text OR
  content.public_banner_page(0,'discovery')<>'[]'::jsonb OR
  content.public_banner_image(reservation_banner_id,image_digest,'reservations') IS DISTINCT FROM image_data OR
  content.public_banner_image(reservation_banner_id,image_digest,'discovery') IS NOT NULL THEN
  RAISE EXCEPTION 'Placement-specific page or image eligibility failed: %',detail;
 END IF;

 RESET ROLE;
 UPDATE reservations.offers SET state='paused' WHERE id=offer_id;
 SET ROLE scope_runtime;
 IF content.list_published_banners('reservations')<>'[]'::jsonb OR
  content.public_banner_image(reservation_banner_id,image_digest,'reservations') IS NOT NULL OR
  reservations.public_banner_offer_eligible(900000000001,offer_id) THEN
  RAISE EXCEPTION 'Withdrawn reservation offer remained public through Content';
 END IF;
END;
$test$;
RESET ROLE;
ROLLBACK;
