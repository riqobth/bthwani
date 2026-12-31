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
category_name text;
category_destination text;
category_icon text;
category_order integer;
    consent_revision bigint;
    indexing_revision bigint;
    first_shop bigint;
    profile_revision bigint;
    business_revision bigint;
    offer_id bigint;
    offer_revision bigint;
    complementary_offer bigint;
    measured_offer bigint;
    customer_subject uuid;
    inquiry_thread bigint;
    basket_items jsonb;
    reminder_id bigint;
    adjustment_order bigint;
    adjustment_total bigint;
    synthetic_clean_video bytea := decode('000000206674797069736f6d0000020069736f6d69736f32617663316d7034310000030b6d6f6f760000006c6d766864000000000000000000000000000003e8000003e800010000010000000000000000000000000100000000000000000000000000000001000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000020000025a7472616b0000005c746b68640000000300000000000000000000000100000000000003e800000000000000000000000000000000000100000000000000000000000000000001000000000000000000000000000040000000001000000018000000000024656474730000001c656c73740000000000000001000003e80000000000010000000001d26d646961000000206d646864000000000000000000000000000040000000400055c400000000002d68646c72000000000000000076696465000000000000000000000000566964656f48616e646c6572000000017d6d696e6600000014766d68640000000100000000000000000000002464696e660000001c6472656600000000000000010000000c75726c20000000010000013d7374626c000000bd737473640000000000000001000000ad617663310000000000000001000000000000000000000000000000000010001800480000004800000000000000010c4c617663206c696278323634000000000000000000000000000000000000000018ffff00000033617663430164000affe100186764000aacd955f97011000003000100000300040f12259601000468ef8fcbfdf8f80000000010706173700000000100000001000000146274727400000000000001580000015800000018737474730000000000000001000000020000200000000014737473730000000000000001000000010000001c7374736300000000000000010000000100000002000000010000001c7374737a0000000000000000000000020000001f0000000c000000147374636f00000000000000010000033b0000003d75647461000000356d657461000000000000002168646c7200000000000000006d6469726170706c00000000000000000000000008696c73740000000866726565000000336d6461740000001b6588840014ffe8ffc2553e5deb9a47fff5acd465703d8daf6c43e100000008419a2118825ffebc','hex');
    synthetic_photo bytea := decode('ffd8ffdb00840006040506050406060506070706080a100a0a09090a140e0f0c1017141818171416161a1d251f1a1b231c1616202c20232627292a29191f2d302d283025282928010707070a080a130a0a13281a161a2828282828282828282828282828282828282828282828282828282828282828282828282828282828282828282828282828ffc00011080018001803012200021101031101ffc401a20000010501010101010100000000000000000102030405060708090a0b100002010303020403050504040000017d01020300041105122131410613516107227114328191a1082342b1c11552d1f02433627282090a161718191a25262728292a3435363738393a434445464748494a535455565758595a636465666768696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5c6c7c8c9cad2d3d4d5d6d7d8d9dae1e2e3e4e5e6e7e8e9eaf1f2f3f4f5f6f7f8f9fa0100030101010101010101010000000000000102030405060708090a0b1100020102040403040705040400010277000102031104052131061241510761711322328108144291a1b1c109233352f0156272d10a162434e125f11718191a262728292a35363738393a434445464748494a535455565758595a636465666768696a737475767778797a82838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5c6c7c8c9cad2d3d4d5d6d7d8d9dae2e3e4e5e6e7e8e9eaf2f3f4f5f6f7f8f9faffda000c03010002110311003f00f348adbdaaec56ded5721b6f6abb15b7b57cdceb9ea61712538adbdaa5fb37b56a456ded52fd9fdab91d7d4f7e9627dd218adbdaaec56ded4d8aaec3dab967367c2e16a487456ded537d9fdaa58aa5ae494ddcfa0a5525ca7fffd9','hex');
    synthetic_video bytea := decode('000000206674797069736f6d0000020069736f6d69736f32617663316d703431000003316d6f6f760000006c6d766864000000000000000000000000000003e8000003e800010000010000000000000000000000000100000000000000000000000000000001000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000020000025c7472616b0000005c746b68640000000300000000000000000000000100000000000003e800000000000000000000000000000000000100000000000000000000000000000001000000000000000000000000000040000000001000000018000000000024656474730000001c656c73740000000000000001000003e80000000000010000000001d46d646961000000206d646864000000000000000000000000000040000000400055c400000000002d68646c72000000000000000076696465000000000000000000000000566964656f48616e646c6572000000017f6d696e6600000014766d68640000000100000000000000000000002464696e660000001c6472656600000000000000010000000c75726c20000000010000013f7374626c000000bf737473640000000000000001000000af61766331000000000000000100000000000000000000000000000000001000180048000000480000000000000001144c61766336312e332e313030206c69627832363400000000000000000000000018ffff00000035617663430164000affe100186764000aacd955f97011000003000100000300040f12259601000668ebe3cb22c0fdf8f80000000010706173700000000100000001000000146274727400000000000016c8000016c800000018737474730000000000000001000000020000200000000014737473730000000000000001000000010000001c7374736300000000000000010000000100000002000000010000001c7374737a000000000000000000000002000002cd0000000c000000147374636f0000000000000001000003610000006175647461000000596d657461000000000000002168646c7200000000000000006d6469726170706c0000000000000000000000002c696c737400000024a9746f6f0000001c6461746100000001000000004c61766636312e312e3130300000000866726565000002e16d646174000002ad0605ffffa9dc45e9bde6d948b7962cd820d923eeef78323634202d20636f7265203136342072333139312034363133616333202d20482e3236342f4d5045472d342041564320636f646563202d20436f70796c65667420323030332d32303234202d20687474703a2f2f7777772e766964656f6c616e2e6f72672f783236342e68746d6c202d206f7074696f6e733a2063616261633d31207265663d33206465626c6f636b3d313a303a3020616e616c7973653d3078333a3078313133206d653d686578207375626d653d37207073793d31207073795f72643d312e30303a302e3030206d697865645f7265663d31206d655f72616e67653d3136206368726f6d615f6d653d31207472656c6c69733d31203878386463743d312063716d3d3020646561647a6f6e653d32312c313120666173745f70736b69703d31206368726f6d615f71705f6f66667365743d2d3220746872656164733d31206c6f6f6b61686561645f746872656164733d3120736c696365645f746872656164733d30206e723d3020646563696d6174653d3120696e7465726c616365643d3020626c757261795f636f6d7061743d3020636f6e73747261696e65645f696e7472613d3020626672616d65733d3320625f707972616d69643d3220625f61646170743d3120625f626961733d30206469726563743d3120776569676874623d31206f70656e5f676f703d3020776569676874703d32206b6579696e743d323530206b6579696e745f6d696e3d32207363656e656375743d343020696e7472615f726566726573683d302072635f6c6f6f6b61686561643d34302072633d637266206d62747265653d31206372663d32332e302071636f6d703d302e36302071706d696e3d302071706d61783d3639207170737465703d342069705f726174696f3d312e34302061713d313a312e30300080000000186588840014fffeecda7e05370c56f9f5d321bde0009157c100000008419a216c412ffebc','hex');
    discount_quote jsonb;
    checkout_review jsonb;
BEGIN
    -- Publish only for a fresh market. Subsequent Operator edits own the head.
    IF NOT EXISTS (SELECT FROM commerce.order_attention_policy_head WHERE version IS NOT NULL) THEN
        SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
          JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
        receipt := commerce.publish_order_attention_policy(reviewer,
          '00000000-0000-4000-8000-00000000d00a',0,300,900,3600);
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Market order attention policy failed';
        END IF;
    END IF;
    -- Publish the initial cancellation choices only for a fresh market.
    -- A later Operator publication remains authoritative on replay.
    IF NOT EXISTS (SELECT FROM commerce.order_cancellation_policy_head WHERE version IS NOT NULL) THEN
        SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
          JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
        receipt := commerce.publish_cancellation_policy(reviewer,
          '00000000-0000-4000-8000-00000000d00c',0,true,true,false,true);
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Market order cancellation policy failed';
        END IF;
    END IF;
    -- Publish optional threshold permissions only on a fresh market.
    IF NOT EXISTS (SELECT FROM merchants.delivery_threshold_platform_head WHERE version IS NOT NULL) THEN
        SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
          JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
        receipt:=merchants.publish_delivery_threshold_policy(reviewer,
          '00000000-0000-4000-8000-00000000d014',0,true,true);
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Market delivery threshold permission failed';
        END IF;
    END IF;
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
    -- Local synthetic Operator account owns the complete assisted-shopping demo journey.
    INSERT INTO shopping.grants(person_id,capability,granted_by)
    SELECT 5, capability, 5 FROM unnest(ARRAY['sourcing_manage','hub_receive','group_assign']) AS capabilities(capability)
    WHERE NOT EXISTS(SELECT FROM shopping.grants g WHERE g.person_id=5
      AND g.capability=capabilities.capability AND g.revoked_at IS NULL);
    INSERT INTO shopping.site_publishers(person_id,active)
    SELECT 5,true WHERE NOT EXISTS(SELECT FROM shopping.site_publishers WHERE person_id=5 AND active);
    SELECT id INTO category_id FROM merchants.discovery_categories
      WHERE name_ar='المقاضي والبقالة التجريبية' AND destination='stores' AND active;
    IF category_id IS NULL THEN
        receipt := merchants.manage_discovery_category(reviewer,0,gen_random_uuid(),NULL,
          jsonb_build_object('nameAr','المقاضي والبقالة التجريبية','destination','stores',
            'icon','groceries','sortOrder',20,'active',true));
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market category failed'; END IF;
        category_id := (receipt->>'id')::bigint;
    END IF;
    FOR category_name,category_destination,category_icon,category_order IN
      SELECT * FROM (VALUES
        ('المطاعم التجريبية','stores','restaurant',10),
        ('المقاضي والبقالة التجريبية','stores','groceries',20),
        ('المخابز التجريبية','stores','bakery',30),
        ('المقاهي التجريبية','stores','restaurant',40),
        ('الأجهزة الإلكترونية التجريبية','stores','electronics',50),
        ('وصل لي','parcels','parcel',900),
        ('التسوق من المواقع العالمية','shopping','shopping-bag',910)
      ) AS categories(name_ar,destination,icon,sort_order)
    LOOP
      IF NOT EXISTS(SELECT FROM merchants.discovery_categories c
        WHERE c.name_ar=category_name AND c.destination=category_destination AND c.active) THEN
        receipt:=merchants.manage_discovery_category(reviewer,0,gen_random_uuid(),NULL,
          jsonb_build_object('nameAr',category_name,'destination',category_destination,
            'icon',category_icon,'sortOrder',category_order,'active',true));
        IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
          RAISE EXCEPTION 'Market discovery category % failed',category_name;
        END IF;
      END IF;
    END LOOP;
    shop := merchants.create_draft(merchant,'00000000-0000-4000-8000-00000000d002','سوق الحي التجريبي');
    IF shop <= 0 OR merchants.save_categorized_draft(merchant,shop,1,'سوق الحي التجريبي',
      'مدينة تجريبية','شارع السوق التجريبي',category_id,'submitted') <> 2
    THEN RAISE EXCEPTION 'Market store creation failed'; END IF;
    IF merchants.review_submission(reviewer,shop,2,'publish','') <> 3
    THEN RAISE EXCEPTION 'Market publication failed'; END IF;
    receipt:=merchants.change_store_media(merchant,shop,false,0,'upload',
      '{"kind":"logo","alt":"شعار سوق الحي التجريبي","rightsConfirmed":true,"rightsReference":"BTHWANI generated local synthetic demo image"}'::jsonb,
      decode('__BTHWANI_DEMO_STORE_LOGO_BASE64__','base64'),NULL);
    IF receipt->>'revision' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Market Store logo upload failed'; END IF;
    receipt:=merchants.change_store_media(merchant,shop,false,1,'upload',
      '{"kind":"cover","alt":"صورة متجر سوق الحي التجريبي","rightsConfirmed":true,"rightsReference":"BTHWANI generated local synthetic demo image"}'::jsonb,
      decode('__BTHWANI_DEMO_STORE_COVER_BASE64__','base64'),NULL);
    IF receipt->>'revision' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Market Store cover upload failed'; END IF;
    receipt:=merchants.change_store_media(merchant,shop,false,2,'submit',NULL,NULL,NULL);
    IF receipt->>'revision' IS DISTINCT FROM '3' THEN RAISE EXCEPTION 'Market Store media submission failed'; END IF;
    receipt:=merchants.change_store_media(reviewer,shop,true,3,'publish',NULL,NULL,NULL);
    IF receipt->>'revision' IS DISTINCT FROM '4' THEN RAISE EXCEPTION 'Market Store media publication failed'; END IF;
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
    receipt := catalog.create_categorized_public_product(reviewer,gen_random_uuid(),
      product_category,'لبن تجريبي','','عبوة','{}'::jsonb,'');
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market fallback product failed'; END IF;
    receipt := catalog.create_catalogue_offer(merchant,shop,(receipt->>'variantId')::bigint,
      gen_random_uuid(),'عبوة',400,'YER',20,true);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market fallback Offer failed'; END IF;
    SELECT a.city_id,a.id INTO STRICT city_id,area_id FROM geography.service_areas a
      WHERE a.name='منطقة تجربة التوصيل' AND a.active;
    IF merchants.set_store_availability_with_city(merchant,shop,1,true,'',true,true,
      NULL,NULL,NULL,ARRAY[area_id],false,true,city_id,'delivery_only') <> 2
    THEN RAISE EXCEPTION 'Market availability failed'; END IF;
    -- Two pickup locations share the Store offer, with distinct available stock.
    -- The first can fulfill two units; the second can fulfill a larger basket.
    receipt := merchants.save_pickup_branch(merchant,shop,
      '00000000-0000-4000-8000-00000000d201',0,'فرع السوق الأول',
      'شارع السوق، المبنى الأول',area_id,true,true);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market first pickup branch failed'; END IF;
    receipt := merchants.save_pickup_branch(merchant,shop,
      '00000000-0000-4000-8000-00000000d202',0,'فرع السوق الثاني',
      'شارع السوق، المبنى الثاني',area_id,true,true);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market second pickup branch failed'; END IF;
    SELECT id,revision INTO STRICT offer_id,offer_revision FROM catalog.store_items
      WHERE store_id=shop ORDER BY id LIMIT 1;
    receipt := inventory.transfer_branch_stock(merchant,shop,offer_id,
      '00000000-0000-4000-8000-00000000d203','00000000-0000-4000-8000-00000000d201',
      'to_branch',2,offer_revision);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market first pickup stock failed'; END IF;
    SELECT revision INTO STRICT offer_revision FROM catalog.store_items WHERE id=offer_id;
    receipt := inventory.transfer_branch_stock(merchant,shop,offer_id,
      '00000000-0000-4000-8000-00000000d204','00000000-0000-4000-8000-00000000d202',
      'to_branch',8,offer_revision);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market second pickup stock failed'; END IF;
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
          synthetic_video,
          encode(sha256(synthetic_video), 'hex'),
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
    -- The second Store is at the simulated device position in local-simulation.ts.
    SELECT store_id INTO STRICT first_shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
    SELECT id,revision INTO STRICT offer_id,offer_revision FROM catalog.store_items WHERE store_id=first_shop ORDER BY id LIMIT 1;
    IF catalog.set_offer_purchase_limit(merchant,first_shop,offer_id,offer_revision,5)<>offer_revision+1 THEN
      RAISE EXCEPTION 'Market purchase limit failed'; END IF;
    receipt:=catalog.owner_offer_preparation_note(merchant,first_shop,offer_id);
    receipt:=catalog.save_offer_preparation_note(merchant,first_shop,offer_id,
      '00000000-0000-4000-8000-00000000d012',(receipt->>'revision')::bigint,receipt->>'identityVersion',true);
    IF receipt->>'enabled' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Market food note permission failed'; END IF;
    -- An editable daily example that remains available throughout the week.
    SELECT id INTO STRICT product_category FROM catalog.product_categories
      WHERE name_ar='تصنيف مخبز التجربة' AND active;
    receipt := catalog.create_categorized_public_product(reviewer,gen_random_uuid(),
      product_category,'عسل تجريبي','','عبوة','{}'::jsonb,'');
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market complement product failed'; END IF;
    receipt := catalog.create_catalogue_offer(merchant,first_shop,(receipt->>'variantId')::bigint,
      gen_random_uuid(),'عبوة',800,'YER',15,true);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market complement Offer failed'; END IF;
    complementary_offer := (receipt->>'itemId')::bigint;
    SELECT revision INTO STRICT offer_revision FROM catalog.store_items WHERE id=offer_id;
    IF catalog.set_offer_complements(merchant,first_shop,offer_id,offer_revision,ARRAY[complementary_offer])<>offer_revision+1
      THEN RAISE EXCEPTION 'Market complementary selection failed'; END IF;
    receipt := catalog.create_categorized_public_product(reviewer,gen_random_uuid(),
      product_category,'تمر تجريبي بالوزن','','كغ','{}'::jsonb,'');
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market measured product failed'; END IF;
    receipt := catalog.create_variable_sale_offer(merchant,first_shop,(receipt->>'variantId')::bigint,
      gen_random_uuid(),'mass',200,'YER',10000,true);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market measured Offer failed'; END IF;
    measured_offer:=(receipt->>'itemId')::bigint;
    receipt:=catalog.owner_offer_preparation_note(merchant,first_shop,measured_offer);
    receipt:=catalog.save_offer_preparation_note(merchant,first_shop,measured_offer,
      '00000000-0000-4000-8000-00000000d013',(receipt->>'revision')::bigint,receipt->>'identityVersion',true);
    IF receipt->>'enabled' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Market measured food note permission failed'; END IF;
    SELECT provider_subject INTO STRICT customer_subject FROM identity.identity_links WHERE person_id=7101;
    receipt:=commerce.send_inquiry(customer_subject,first_shop,NULL,false,
      '00000000-0000-4000-8000-00000000d004','هل يتوفر التمر بالكمية المطلوبة؟',measured_offer);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market Store inquiry failed'; END IF;
    inquiry_thread := (commerce.inquiry_page(customer_subject,first_shop,NULL,false,NULL)->>'inquiryId')::bigint;
    receipt:=commerce.send_inquiry_visual(customer_subject,first_shop,NULL,false,
      '00000000-0000-4000-8000-00000000d006','image/jpeg',synthetic_photo,sha256(synthetic_photo),measured_offer);
    IF receipt->>'image' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Market inquiry photo failed'; END IF;
    receipt:=commerce.send_inquiry_visual(merchant,first_shop,inquiry_thread,true,
      '00000000-0000-4000-8000-00000000d007','video/mp4',synthetic_clean_video,sha256(synthetic_clean_video),measured_offer);
    IF receipt->>'video' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Market inquiry video failed'; END IF;
    receipt := promotions.create_store_coupon(merchant,first_shop,'SMARTDEMO','خصم تجريبي',
      'percent_bps',1000,NULL,0,NULL,true,NULL,NULL);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market coupon failed'; END IF;
    receipt := promotions.create_campaign_with_budget(merchant,first_shop,(receipt->>'id')::bigint,
      'حملة المجموعة التجريبية',now()-interval '1 hour',now()+interval '7 days',false,NULL,NULL);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market campaign failed'; END IF;
    SELECT revision INTO STRICT offer_revision FROM catalog.store_items WHERE id=offer_id;
    IF catalog.set_offer_hours(merchant,first_shop,offer_id,offer_revision,
      (SELECT jsonb_agg('[{"opensAt":"00:00","closesAt":"24:00"}]'::jsonb ORDER BY n) FROM generate_series(1,7) n)
    )<>offer_revision+1 THEN RAISE EXCEPTION 'Market Offer hours failed'; END IF;
    SELECT revision INTO STRICT profile_revision FROM merchants.store_drafts WHERE store_id=first_shop;
    IF merchants.set_store_discovery_location(merchant,first_shop,0,profile_revision,15.3794,44.201)<>1 THEN
      RAISE EXCEPTION 'Market first Store location failed'; END IF;
    SELECT revision INTO STRICT profile_revision FROM merchants.store_drafts WHERE store_id=shop;
    IF merchants.set_store_discovery_location(merchant,shop,0,profile_revision,15.3694,44.191)<>1 THEN
      RAISE EXCEPTION 'Market second Store location failed'; END IF;
    SELECT coalesce((SELECT v.revision FROM merchants.store_business_versions v
      JOIN merchants.store_owners o ON o.merchant_id=v.merchant_id WHERE o.store_id=shop),0)
      INTO business_revision;
    IF merchants.change_store_business_link(merchant,first_shop,shop,'link',business_revision,
       '00000000-0000-4000-8000-00000000d003')<1 THEN
      RAISE EXCEPTION 'Market Store association failed'; END IF;
    -- The local clock adjustment simulates a due reminder for the history
    -- example. Consent and delivery still use the owning operations.
    basket_items:=jsonb_build_array(jsonb_build_object('storeId',first_shop,'itemId',offer_id,'quantity',1));
    receipt:=notifications.set_basket_reminder(customer_subject,
      '00000000-0000-4000-8000-00000000d008',true,basket_items);
    IF receipt->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Market reminder consent failed'; END IF;
    reminder_id:=(receipt->>'id')::bigint;
    UPDATE notifications.basket_reminders SET created_at=created_at-interval '2 days',due_at=due_at-interval '2 days'
      WHERE id=reminder_id;
    receipt:=notifications.reconcile_basket_reminder(customer_subject,reminder_id,basket_items);
    IF receipt->>'state' IS DISTINCT FROM 'delivered' THEN RAISE EXCEPTION 'Market reminder delivery failed'; END IF;
    receipt:=notifications.set_basket_reminder(customer_subject,
      '00000000-0000-4000-8000-00000000d009',true,basket_items);
    IF receipt->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Market pending reminder failed'; END IF;
    -- Leave one unpaid pending order for Customer cancellation and Merchant
    -- rejection. The domain reserves stock and captures the published policy.
    -- The Store request guard above preserves subsequent order decisions.
    SELECT a.id INTO STRICT area_id FROM geography.service_areas a
      WHERE a.name='منطقة تجربة التوصيل' AND a.active;
    -- Explicit zero base fee for this synthetic area. Preserve later edits.
    IF NOT EXISTS(SELECT FROM geography.service_area_geofences WHERE service_area_id=area_id) THEN
      receipt:=geography.set_service_area_geofence(reviewer,area_id,'circle',15.3794,44.201,5000,
        NULL,0,'YER',NULL);
      IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Market delivery base fee failed'; END IF;
    END IF;
    offer_id := (SELECT id FROM catalog.store_items WHERE store_id=first_shop ORDER BY id LIMIT 1);
    SELECT promotions.public_discount_quote(first_shop,i.price_minor,i.currency) INTO STRICT discount_quote
      FROM catalog.store_items i WHERE i.id=offer_id;
    checkout_review:=jsonb_strip_nulls(jsonb_build_object('campaignId',discount_quote#>'{discount,campaignId}',
      'code',discount_quote#>'{discount,code}','discountMinor',coalesce(discount_quote#>'{discount,discountMinor}','0'::jsonb)));
    IF commerce.save_checkout_attempt(customer_subject,'00000000-0000-4000-8000-00000000d00e',
      jsonb_build_object('requestId','00000000-0000-4000-8000-00000000d00e','storeId',first_shop,
       'automaticDiscountReview',checkout_review))<>1 THEN RAISE EXCEPTION 'Market checkout review failed'; END IF;
    IF commerce.create_order_with_tender(customer_subject,first_shop,
      '00000000-0000-4000-8000-00000000d00e',ARRAY[offer_id],ARRAY[1],
      'delivery',area_id,'شارع التوصيل التجريبي','مستلم تجريبي','bthwani',
      NULL,NULL,discount_quote#>>'{discount,code}','wallet',false)<=0 THEN
      RAISE EXCEPTION 'Market pending cancellation order failed';
    END IF;
    PERFORM commerce.close_checkout_attempt(customer_subject,'00000000-0000-4000-8000-00000000d00e');
    -- A paid, accepted order with an outstanding whole-line removal proposal.
    -- Replay leaves the Customer's decision untouched.
    SELECT promotions.public_discount_quote(first_shop,sum(i.price_minor)::bigint,min(i.currency))
      INTO STRICT discount_quote FROM catalog.store_items i WHERE i.id IN (offer_id,complementary_offer);
    checkout_review:=jsonb_strip_nulls(jsonb_build_object('campaignId',discount_quote#>'{discount,campaignId}',
      'code',discount_quote#>'{discount,code}','discountMinor',coalesce(discount_quote#>'{discount,discountMinor}','0'::jsonb)));
    IF commerce.save_checkout_attempt(customer_subject,'00000000-0000-4000-8000-00000000d00f',
      jsonb_build_object('requestId','00000000-0000-4000-8000-00000000d00f','storeId',first_shop,
       'automaticDiscountReview',checkout_review))<>1 THEN RAISE EXCEPTION 'Market adjustment review failed'; END IF;
    adjustment_order:=commerce.create_order_with_tender(customer_subject,first_shop,
      '00000000-0000-4000-8000-00000000d00f',
      ARRAY[offer_id,complementary_offer]::bigint[],ARRAY[1,1],
      'delivery',area_id,'شارع التوصيل التجريبي','مستلم تجريبي','bthwani',
      NULL,NULL,discount_quote#>>'{discount,code}','wallet',false);
    PERFORM commerce.close_checkout_attempt(customer_subject,'00000000-0000-4000-8000-00000000d00f');
    IF adjustment_order<=0 THEN RAISE EXCEPTION 'Market item removal checkout failed'; END IF;
    SELECT total_minor INTO STRICT adjustment_total FROM commerce.orders WHERE id=adjustment_order;
    IF finance.hold_order_payment_fenced(customer_subject,adjustment_order,
      '00000000-0000-4000-8000-00000000d010',1,adjustment_total,'YER')<=0
    THEN RAISE EXCEPTION 'Market item removal payment failed'; END IF;
    IF commerce.transition_store_order(merchant,first_shop,adjustment_order,1,'accept')<>2
    THEN RAISE EXCEPTION 'Market item removal acceptance failed'; END IF;
    receipt:=commerce.propose_order_item_removal(merchant,first_shop,adjustment_order,2,
      '00000000-0000-4000-8000-00000000d011',ARRAY[complementary_offer]::bigint[],'الصنف غير متوفر في المتجر');
    IF receipt->>'state' IS DISTINCT FROM 'pending' THEN
      RAISE EXCEPTION 'Market item removal proposal failed'; END IF;
    -- Fictional Store thresholds are settings only. No fee or sponsor is implied.
    receipt:=merchants.owner_store_delivery_thresholds(merchant,first_shop);
    IF (receipt->>'version')::bigint=0 AND (receipt->>'allowStoreMinimum')::boolean
      AND (receipt->>'allowStoreFreeThreshold')::boolean THEN
      receipt:=merchants.save_store_delivery_thresholds(merchant,first_shop,
        '00000000-0000-4000-8000-00000000d015',0,(receipt->>'platformVersion')::bigint,'YER',1000,5000);
      IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Market Store delivery thresholds failed';
      END IF;
    END IF;
    -- A synthetic exemption proposal awaits the Store owner's consent.
    -- No charge, funding posting or production activation is implied.
    receipt:=finance.owner_delivery_funding(merchant,first_shop,'YER');
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'Market delivery funding read failed'; END IF;
    IF jsonb_array_length(receipt->'versions')=0 THEN
      receipt:=finance.propose_delivery_funding(reviewer,first_shop,'YER',
        '00000000-0000-4000-8000-00000000d016',NULL,'platform');
      IF receipt->>'versionId' IS DISTINCT FROM '00000000-0000-4000-8000-00000000d016'
      THEN RAISE EXCEPTION 'Market delivery funding proposal failed'; END IF;
    END IF;
END;
$$;

-- A published contact-only profile is independent of ordering and market consent.
-- Preserve subsequent owner edits when the synthetic market is replayed.
DO $$
DECLARE merchant uuid; reviewer uuid; shop bigint; category_id bigint; consent_revision bigint; receipt jsonb;
BEGIN
 IF EXISTS(SELECT FROM merchants.store_drafts WHERE request_id='00000000-0000-4000-8000-00000000d031') THEN RETURN; END IF;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT id INTO STRICT category_id FROM merchants.discovery_categories
 WHERE name_ar='المقاضي والبقالة التجريبية' AND active;
 shop:=merchants.create_draft(merchant,'00000000-0000-4000-8000-00000000d031','ورشة التواصل التجريبية');
 IF shop<=0 OR merchants.save_categorized_draft(merchant,shop,1,'ورشة التواصل التجريبية',
  'مدينة تجريبية','شارع الورشة التجريبي',category_id,'submitted')<>2
  OR merchants.review_submission(reviewer,shop,2,'publish','')<>3
 THEN RAISE EXCEPTION 'Synthetic contact-only profile publication failed'; END IF;
 SELECT d.consent_revision INTO STRICT consent_revision FROM merchants.store_drafts d WHERE d.store_id=shop;
 IF merchants.set_marketplace_consent(merchant,shop,consent_revision,true)<=0
 THEN RAISE EXCEPTION 'Synthetic contact-only market consent failed'; END IF;
 receipt:=merchants.set_store_business_contact(merchant,shop,
  '00000000-0000-4000-8000-00000000d032',0,true,'+12025550101','+12025550102');
 IF receipt->>'revision' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Synthetic public business contact failed'; END IF;
END;
$$;

-- The bakery's informational preparation estimate is set once.
DO $$
DECLARE merchant uuid; shop bigint; state jsonb;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 state:=merchants.owner_store_preparation_estimate(merchant,shop);
 IF state->>'revision' IS DISTINCT FROM '0' THEN RETURN; END IF;
 state:=merchants.save_store_preparation_estimate(merchant,shop,
  '00000000-0000-4000-8000-00000000d041',0,25);
 IF state->>'revision' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Synthetic preparation estimate failed'; END IF;
END;
$$;
