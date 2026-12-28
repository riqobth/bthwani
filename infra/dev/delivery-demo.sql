-- Explicit opt-in only on the synthetic Compose database. On conflict with
-- other fixtures abort the transaction rather than attaching to their people.
DO $$
DECLARE
    buyer uuid := '@customer';
    courier uuid := '@captain';
    reviewer uuid := gen_random_uuid();
    merchant uuid;
    shop bigint;
    item bigint;
    purchase bigint;
    city_id bigint;
    area_id bigint;
    category_id bigint;
    category_receipt jsonb;
    product_category bigint;
    product_receipt jsonb;
    offer_receipt jsonb;
    consent_revision bigint;
    indexing_revision bigint;
    wallet_ref uuid := gen_random_uuid();
    transfer_ref uuid := gen_random_uuid();
    receipt jsonb;
BEGIN
    IF NOT EXISTS (SELECT FROM identity.identity_links WHERE provider_subject=buyer AND person_id=7101)
       OR NOT EXISTS (SELECT FROM identity.identity_links WHERE provider_subject=courier AND person_id=7102)
    THEN RAISE EXCEPTION 'Demo participants are not provisioned'; END IF;
    SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
    IF EXISTS (SELECT FROM identity.people WHERE id=7103) THEN
        IF NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
                       WHERE l.person_id=7103) THEN
            RAISE EXCEPTION 'Conflicting demo reviewer';
        END IF;
        SELECT s.id INTO STRICT shop FROM merchants.published_stores s
          JOIN merchants.store_owners o ON o.store_id=s.id
          JOIN merchants.merchants m ON m.id=o.merchant_id AND m.person_id=1
          WHERE s.name='مخبز التجربة';
    ELSE
        INSERT INTO identity.people VALUES (7103);
        INSERT INTO identity.identity_links VALUES (reviewer,7103);
        INSERT INTO operators.operators VALUES (7103,7103,'active');
        SELECT id INTO category_id FROM merchants.discovery_categories
          WHERE name_ar='فئة مخبز التجربة المحلية' AND destination='stores' AND active;
        IF category_id IS NULL THEN
            category_receipt := merchants.manage_discovery_category(reviewer,0,gen_random_uuid(),NULL,
                jsonb_build_object('nameAr','فئة مخبز التجربة المحلية','destination','stores',
                    'icon','bakery','sortOrder',10,'active',true));
            IF jsonb_typeof(category_receipt) IS DISTINCT FROM 'object' THEN
                RAISE EXCEPTION 'Demo discovery category creation failed';
            END IF;
            category_id := (category_receipt->>'id')::bigint;
        END IF;
        shop := merchants.create_draft(merchant,gen_random_uuid(),'مخبز التجربة');
        IF shop <= 0 OR merchants.save_categorized_draft(merchant,shop,1,'مخبز التجربة','مدينة تجريبية','شارع تجريبي',category_id,'submitted') <> 2 THEN
            RAISE EXCEPTION 'Demo Store creation failed';
        END IF;
        IF merchants.review_submission(reviewer,shop,2,'publish','') <> 3 THEN
            RAISE EXCEPTION 'Demo Store publication failed';
        END IF;
        INSERT INTO fulfillment.memberships VALUES (7102,shop,true);
        SELECT id INTO product_category FROM catalog.product_categories
          WHERE name_ar='تصنيف مخبز التجربة' AND active;
        IF product_category IS NULL THEN
            category_receipt := catalog.manage_product_category(reviewer,'create',0,gen_random_uuid(),NULL,
                jsonb_build_object('nameAr','تصنيف مخبز التجربة','nameEn','Synthetic bakery',
                    'aliases','[]'::jsonb,'active',true,'parentId',NULL,'sortOrder',10,'icon','grid'));
            IF jsonb_typeof(category_receipt) IS DISTINCT FROM 'object' THEN
                RAISE EXCEPTION 'Demo catalogue category creation failed';
            END IF;
            product_category := (category_receipt->>'id')::bigint;
        END IF;
        product_receipt := catalog.create_categorized_public_product(reviewer,gen_random_uuid(),
            product_category,'خبز بر','','رغيف','{}'::jsonb,'');
        IF jsonb_typeof(product_receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Demo catalogue product creation failed';
        END IF;
        offer_receipt := catalog.create_catalogue_offer(merchant,shop,
            (product_receipt->>'variantId')::bigint,gen_random_uuid(),'رغيف',300,'YER',10,true);
        IF jsonb_typeof(offer_receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Demo catalogue offer creation failed';
        END IF;
        item := (offer_receipt->>'itemId')::bigint;
        city_id := geography.create_city(reviewer,'YE','مدينة تجربة التوصيل');
        area_id := geography.create_service_area(reviewer,city_id,'منطقة تجربة التوصيل');
        IF city_id <= 0 OR area_id <= 0 OR
           merchants.set_store_availability_with_city(merchant,shop,1,true,'',true,true,
             NULL,NULL,NULL,ARRAY[area_id],false,true,city_id,'delivery_only') <> 2 THEN
            RAISE EXCEPTION 'Demo destination approval failed';
        END IF;
        purchase := commerce.create_order_with_pin(buyer,shop,gen_random_uuid(),ARRAY[item],ARRAY[2],
            'delivery',area_id,'شارع التوصيل التجريبي','مستلم تجريبي','bthwani',
            NULL,NULL,NULL,'wallet',false,NULL,NULL);
        INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id,merchant_id)
        VALUES ('synthetic-a',wallet_ref,'customer',7101,NULL);
        receipt := finance.reconcile_synthetic_topup(reviewer,'synthetic-a',transfer_ref,wallet_ref,
            'confirmed','YER',600,0,600);
        IF purchase <= 0 OR receipt->>'status' <> 'confirmed' THEN
            RAISE EXCEPTION 'Demo order creation failed';
        END IF;
        UPDATE operators.operators SET state='suspended' WHERE person_id=7103;
        IF finance.hold_order_payment_fenced(buyer,purchase,gen_random_uuid(),1,600,'YER') <= 0 THEN
            RAISE EXCEPTION 'Demo hold failed';
        END IF;
        IF commerce.transition_store_order(merchant,shop,purchase,1,'accept') <> 2 THEN
            RAISE EXCEPTION 'Demo acceptance failed';
        END IF;
        IF commerce.transition_store_order(merchant,shop,purchase,2,'mark_ready') <> 3 THEN
            RAISE EXCEPTION 'Demo preparation failed';
        END IF;
    END IF;
    -- The demo merchant explicitly opts into marketplace discovery.
    SELECT d.consent_revision,d.search_indexing_revision INTO STRICT consent_revision,indexing_revision
      FROM merchants.store_drafts d WHERE d.store_id=shop;
    IF merchants.set_marketplace_consent(merchant,shop,consent_revision,true)<=0
      OR merchants.set_store_search_indexing(merchant,shop,indexing_revision,true)<=0
    THEN RAISE EXCEPTION 'Demo discovery consent failed'; END IF;
END;
$$;
