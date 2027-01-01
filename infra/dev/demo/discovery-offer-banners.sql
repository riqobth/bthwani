-- Repository-owned synthetic artwork and destinations for the local market.
DO $$
DECLARE
 actor uuid;
 item record;
 created jsonb;
 uploaded jsonb;
 published jsonb;
 banner_id bigint;
BEGIN
 SELECT l.provider_subject INTO STRICT actor FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 FOR item IN SELECT * FROM (VALUES
  ('00000000-0000-4000-8000-00000000d081'::uuid,'discovery_offers','مخبز التجربة','مخبوزات طازجة',
   decode('__BTHWANI_DEMO_BAKERY_OFFER_BASE64__','base64'),10),
  ('00000000-0000-4000-8000-00000000d082'::uuid,'discovery_offers','سوق الحي التجريبي','اكتشف سوق الحي',
   decode('__BTHWANI_DEMO_MARKET_OFFER_BASE64__','base64'),20),
  ('00000000-0000-4000-8000-00000000d083'::uuid,'discovery','مخبز التجربة','مخبوزات طازجة',
   decode('__BTHWANI_DEMO_TOP_0_BASE64__','base64'),10),
  ('00000000-0000-4000-8000-00000000d084'::uuid,'discovery','سوق الحي التجريبي','اكتشف سوق الحي',
   decode('__BTHWANI_DEMO_TOP_1_BASE64__','base64'),20)
 ) AS v(request_id,placement,store_name,title,image_data,sort_order)
 LOOP
  IF EXISTS(SELECT FROM content.banner_creations WHERE request_id=item.request_id) THEN CONTINUE; END IF;
  created:=content.operator_create_banner(actor,item.request_id,item.placement,item.title,'','',
    jsonb_build_object('kind','store','storeId',(SELECT store_id FROM merchants.store_drafts WHERE original_name=item.store_name)),
    'highlight','draft',item.sort_order);
  IF created->>'outcome' IS DISTINCT FROM 'created' THEN RAISE EXCEPTION 'Synthetic offer banner creation failed'; END IF;
  banner_id:=(created->'banner'->>'id')::bigint;
  uploaded:=content.set_operator_banner_image(banner_id,1,item.image_data,item.title,
    'BTHWANI generated local synthetic demo artwork',actor);
  published:=content.operator_update_banner(banner_id,(uploaded->>'revision')::bigint,item.placement,
    item.title,'','',jsonb_build_object('kind','store','storeId',(SELECT store_id FROM merchants.store_drafts WHERE original_name=item.store_name)),
    'highlight','published',item.sort_order);
  IF published->>'outcome' IS DISTINCT FROM 'updated' THEN RAISE EXCEPTION 'Synthetic offer banner publication failed'; END IF;
 END LOOP;
END;
$$;
