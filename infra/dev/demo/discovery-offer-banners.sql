-- Repository-owned synthetic artwork and destinations for the local market.
DO $$
DECLARE
 actor uuid;
 item record;
 created jsonb;
 uploaded jsonb;
 published jsonb;
 banner_id bigint;
 destination jsonb;
BEGIN
 SELECT l.provider_subject INTO STRICT actor FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 FOR item IN SELECT * FROM (VALUES
  ('00000000-0000-4000-8000-00000000d081'::uuid,'discovery_offers','store','مخبز التجربة','مخبوزات طازجة',
   decode('__BTHWANI_DEMO_BAKERY_OFFER_BASE64__','base64'),10),
  ('00000000-0000-4000-8000-00000000d082'::uuid,'discovery_offers','store','سوق الحي التجريبي','اكتشف سوق الحي',
   decode('__BTHWANI_DEMO_MARKET_OFFER_BASE64__','base64'),20),
  ('00000000-0000-4000-8000-00000000d085'::uuid,'discovery','parcels',NULL,'وصل أغراضك مع وصل لي',
   decode('__BTHWANI_DEMO_HOME_PARCELS_BASE64__','base64'),10),
  ('00000000-0000-4000-8000-00000000d086'::uuid,'discovery','reservations',NULL,'احجز موعدك بسهولة',
   decode('__BTHWANI_DEMO_HOME_RESERVATIONS_BASE64__','base64'),20),
  ('00000000-0000-4000-8000-00000000d087'::uuid,'discovery','browse',NULL,'اكتشف متاجر بثواني',
   decode('__BTHWANI_DEMO_HOME_MARKET_BASE64__','base64'),30)
 ) AS v(request_id,placement,kind,store_name,title,image_data,sort_order)
 LOOP
  IF EXISTS(SELECT FROM content.banner_creations WHERE request_id=item.request_id) THEN CONTINUE; END IF;
  destination:=CASE WHEN item.kind='store' THEN jsonb_build_object('kind','store','storeId',
   (SELECT store_id FROM merchants.store_drafts WHERE original_name=item.store_name))
   ELSE jsonb_build_object('kind',item.kind) END;
  created:=content.operator_create_banner(actor,item.request_id,item.placement,item.title,'','',
    destination,'highlight','draft',item.sort_order);
  IF created->>'outcome' IS DISTINCT FROM 'created' THEN RAISE EXCEPTION 'Synthetic banner creation failed'; END IF;
  banner_id:=(created->'banner'->>'id')::bigint;
  uploaded:=content.set_operator_banner_image(banner_id,1,item.image_data,item.title,
    'BTHWANI generated local synthetic demo artwork',actor);
  published:=content.operator_update_banner(banner_id,(uploaded->>'revision')::bigint,item.placement,
    item.title,'','',destination,'highlight','published',item.sort_order);
  IF published->>'outcome' IS DISTINCT FROM 'updated' THEN RAISE EXCEPTION 'Synthetic banner publication failed'; END IF;
 END LOOP;
END;
$$;
