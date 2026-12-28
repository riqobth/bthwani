-- Additional daily market store. Run only against the owned synthetic profile.
DO $$
DECLARE
    merchant uuid;
    reviewer uuid;
    shop bigint;
    category_id bigint;
    product_category bigint;
    city_id bigint;
    area_id bigint;
    receipt jsonb;
    consent_revision bigint;
    indexing_revision bigint;
BEGIN
    -- The request key identifies this creation, even after a rename or unpublication.
    SELECT d.store_id INTO shop FROM merchants.store_drafts d
      WHERE d.request_id='00000000-0000-4000-8000-00000000d002';
    IF FOUND THEN
        IF NOT EXISTS (SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
          WHERE o.store_id=shop AND m.person_id=1) THEN
            RAISE EXCEPTION 'Conflicting local market store';
        END IF;
        RETURN;
    END IF;
    SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
    SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
      JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
    SELECT id INTO category_id FROM merchants.discovery_categories
      WHERE name_ar='متاجر البقالة التجريبية' AND destination='stores' AND active;
    IF category_id IS NULL THEN
        receipt := merchants.manage_discovery_category(reviewer,0,gen_random_uuid(),NULL,
          jsonb_build_object('nameAr','متاجر البقالة التجريبية','destination','stores',
            'icon','grid','sortOrder',20,'active',true));
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market category failed'; END IF;
        category_id := (receipt->>'id')::bigint;
    END IF;
    shop := merchants.create_draft(merchant,'00000000-0000-4000-8000-00000000d002','سوق الحي التجريبي');
    IF shop <= 0 OR merchants.save_categorized_draft(merchant,shop,1,'سوق الحي التجريبي',
      'مدينة تجريبية','شارع السوق التجريبي',category_id,'submitted') <> 2
    THEN RAISE EXCEPTION 'Market store creation failed'; END IF;
    IF merchants.review_submission(reviewer,shop,2,'publish','') <> 3
    THEN RAISE EXCEPTION 'Market publication failed'; END IF;
    SELECT id INTO product_category FROM catalog.product_categories WHERE name_ar='ألبان تجريبية' AND active;
    IF product_category IS NULL THEN
        receipt := catalog.manage_product_category(reviewer,'create',0,gen_random_uuid(),NULL,
          jsonb_build_object('nameAr','ألبان تجريبية','nameEn','Synthetic dairy','aliases','[]'::jsonb,
            'active',true,'parentId',NULL,'sortOrder',20,'icon','grid'));
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market product category failed'; END IF;
        product_category := (receipt->>'id')::bigint;
    END IF;
    receipt := catalog.create_categorized_public_product(reviewer,gen_random_uuid(),
      product_category,'حليب','','عبوة','{}'::jsonb,'');
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market product failed'; END IF;
    receipt := catalog.create_catalogue_offer(merchant,shop,(receipt->>'variantId')::bigint,
      gen_random_uuid(),'عبوة',500,'YER',25,true);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market offer failed'; END IF;
    SELECT a.city_id,a.id INTO STRICT city_id,area_id FROM geography.service_areas a
      WHERE a.name='منطقة تجربة التوصيل' AND a.active;
    IF merchants.set_store_availability_with_city(merchant,shop,1,true,'',true,true,
      NULL,NULL,NULL,ARRAY[area_id],false,true,city_id,'delivery_only') <> 2
    THEN RAISE EXCEPTION 'Market availability failed'; END IF;
    SELECT d.consent_revision,d.search_indexing_revision INTO STRICT consent_revision,indexing_revision
      FROM merchants.store_drafts d WHERE d.store_id=shop;
    IF merchants.set_marketplace_consent(merchant,shop,consent_revision,true)<=0
      OR merchants.set_store_search_indexing(merchant,shop,indexing_revision,true)<=0
    THEN RAISE EXCEPTION 'Market discovery consent failed'; END IF;
    IF NOT EXISTS (SELECT FROM fulfillment.captain_join_requests
      WHERE request_id='00000000-0000-4000-8000-00000000c001') THEN
        receipt := fulfillment.submit_captain_join_request(
          '00000000-0000-4000-8000-00000000c001',
          'خالد المنصور (تجريبي)',
          '777000199',
          'مدينة تجريبية',
          'motorcycle',
          'خبرة تجريبية في توصيل الطلبات',
          true
        );
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Market captain join request failed';
        END IF;
    END IF;
    IF NOT EXISTS (SELECT FROM content.discovery_reels
      WHERE request_id='00000000-0000-4000-8000-00000000d101') THEN
        receipt := content.operator_create_reel(
          reviewer,
          '00000000-0000-4000-8000-00000000d101',
          shop,
          'store',
          shop,
          'جولة في سوق الحي التجريبي',
          'منتجات طازجة متاحة الآن للطلب المباشر.',
          E'\\x000000186674797069736f6d0000020069736f6d69736f32'::bytea,
          encode(sha256(E'\\x000000186674797069736f6d0000020069736f6d69736f32'::bytea), 'hex'),
          NULL,
          NULL,
          'local-synthetic-market-reel',
          true,
          10,
          NULL,
          NULL,
          true
        );
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Market discovery reel failed';
        END IF;
    END IF;
END;
$$;
