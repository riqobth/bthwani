-- SQL verification for centrally managed Discovery Reels.
-- Run inside a disposable migrated PostgreSQL database.
BEGIN;

DO $$
DECLARE
    v_op_subject uuid := '11111111-1111-4111-8111-111111111201';
    v_merch_subject uuid := '11111111-1111-4111-8111-111111111202';
    v_other_subject uuid := '11111111-1111-4111-8111-111111111203';
    v_op_person bigint := 909881;
    v_merch_person bigint := 909882;
    v_other_person bigint := 909883;
    v_merch_id bigint;
    v_store_id bigint;
    v_other_store_id bigint;
    v_cat_id bigint;
    v_product_cat_id bigint;
    v_foreign_offer_id bigint;
    v_mp4 bytea := decode('000000206674797069736f6d0000020069736f6d69736f32617663316d703431000003316d6f6f760000006c6d766864000000000000000000000000000003e8000003e800010000010000000000000000000000000100000000000000000000000000000001000000000000000000000000000040000000000000000000000000000000000000000000000000000000000000020000025c7472616b0000005c746b68640000000300000000000000000000000100000000000003e800000000000000000000000000000000000100000000000000000000000000000001000000000000000000000000000040000000001000000018000000000024656474730000001c656c73740000000000000001000003e80000000000010000000001d46d646961000000206d646864000000000000000000000000000040000000400055c400000000002d68646c72000000000000000076696465000000000000000000000000566964656f48616e646c6572000000017f6d696e6600000014766d68640000000100000000000000000000002464696e660000001c6472656600000000000000010000000c75726c20000000010000013f7374626c000000bf737473640000000000000001000000af61766331000000000000000100000000000000000000000000000000001000180048000000480000000000000001144c61766336312e332e313030206c69627832363400000000000000000000000018ffff00000035617663430164000affe100186764000aacd955f97011000003000100000300040f12259601000668ebe3cb22c0fdf8f80000000010706173700000000100000001000000146274727400000000000016c8000016c800000018737474730000000000000001000000020000200000000014737473730000000000000001000000010000001c7374736300000000000000010000000100000002000000010000001c7374737a000000000000000000000002000002cd0000000c000000147374636f0000000000000001000003610000006175647461000000596d657461000000000000002168646c7200000000000000006d6469726170706c0000000000000000000000002c696c737400000024a9746f6f0000001c6461746100000001000000004c61766636312e312e3130300000000866726565000002e16d646174000002ad0605ffffa9dc45e9bde6d948b7962cd820d923eeef78323634202d20636f7265203136342072333139312034363133616333202d20482e3236342f4d5045472d342041564320636f646563202d20436f70796c65667420323030332d32303234202d20687474703a2f2f7777772e766964656f6c616e2e6f72672f783236342e68746d6c202d206f7074696f6e733a2063616261633d31207265663d33206465626c6f636b3d313a303a3020616e616c7973653d3078333a3078313133206d653d686578207375626d653d37207073793d31207073795f72643d312e30303a302e3030206d697865645f7265663d31206d655f72616e67653d3136206368726f6d615f6d653d31207472656c6c69733d31203878386463743d312063716d3d3020646561647a6f6e653d32312c313120666173745f70736b69703d31206368726f6d615f71705f6f66667365743d2d3220746872656164733d31206c6f6f6b61686561645f746872656164733d3120736c696365645f746872656164733d30206e723d3020646563696d6174653d3120696e7465726c616365643d3020626c757261795f636f6d7061743d3020636f6e73747261696e65645f696e7472613d3020626672616d65733d3320625f707972616d69643d3220625f61646170743d3120625f626961733d30206469726563743d3120776569676874623d31206f70656e5f676f703d3020776569676874703d32206b6579696e743d323530206b6579696e745f6d696e3d32207363656e656375743d343020696e7472615f726566726573683d302072635f6c6f6f6b61686561643d34302072633d637266206d62747265653d31206372663d32332e302071636f6d703d302e36302071706d696e3d302071706d61783d3639207170737465703d342069705f726174696f3d312e34302061713d313a312e30300080000000186588840014fffeecda7e05370c56f9f5d321bde0009157c100000008419a216c412ffebc', 'hex');
    v_sha text := encode(sha256(v_mp4), 'hex');
    v_res jsonb;
    v_op_reel_id bigint;
    v_merch_reel_id bigint;
    v_reservation_category_id bigint;
    v_reservation_offer_id bigint;
    v_reservation_offer_command uuid := '44444444-4444-4444-8444-444444444406';
    v_reservation_reel_id bigint;
    v_reservation_draft_reel_id bigint;
    v_bulk_reel_index integer;
    v_pause_command uuid := '44444444-4444-4444-8444-444444444409';
    v_pause_result jsonb;
BEGIN
    INSERT INTO identity.people(id) VALUES (v_op_person), (v_merch_person), (v_other_person)
    ON CONFLICT (id) DO NOTHING;
    INSERT INTO identity.identity_links(provider_subject, person_id)
    VALUES (v_op_subject, v_op_person), (v_merch_subject, v_merch_person), (v_other_subject, v_other_person)
    ON CONFLICT (provider_subject) DO NOTHING;
    INSERT INTO operators.operators(id, person_id, state)
    VALUES (v_op_person, v_op_person, 'active')
    ON CONFLICT (id) DO NOTHING;

    SELECT id INTO v_cat_id FROM merchants.discovery_categories WHERE destination = 'stores' AND active LIMIT 1;
    IF v_cat_id IS NULL THEN
        v_res := merchants.manage_discovery_category(v_op_subject, 0, gen_random_uuid(), NULL,
            jsonb_build_object('nameAr', 'تصنيف ريلز اختباري', 'destination', 'stores', 'icon', 'grid', 'sortOrder', 90, 'active', true));
        v_cat_id := (v_res->>'id')::bigint;
    END IF;

    -- Register merchant and create published store.
    INSERT INTO merchants.merchants(id, person_id, state) VALUES (909882, v_merch_person, 'active') RETURNING id INTO v_merch_id;
    v_store_id := merchants.create_draft(v_merch_subject, '33333333-3333-4333-8333-333333333301', 'متجر ريلز اختباري');
    PERFORM merchants.save_categorized_draft(v_merch_subject, v_store_id, 1, 'متجر ريلز اختباري', 'مدينة اختبار', 'شارع اختبار', v_cat_id, 'submitted');
    PERFORM merchants.review_submission(v_op_subject, v_store_id, 2, 'publish', '');

    -- Another merchant store (unpublished).
    INSERT INTO merchants.merchants(id, person_id, state) VALUES (909883, v_other_person, 'active');
    v_other_store_id := merchants.create_draft(v_other_subject, '33333333-3333-4333-8333-333333333302', 'متجر غير منشور');

    -- Non-operator cannot list or create operator reels.
    IF content.operator_list_reels(v_merch_subject, NULL, 50) IS DISTINCT FROM '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator list reels';
    END IF;
    IF content.operator_create_reel(v_merch_subject, '44444444-4444-4444-8444-444444444401', v_store_id, 'store', v_store_id, 'ريل غير مصرح', NULL, v_mp4, v_sha, NULL, NULL, 'rights', true, 10, NULL, NULL, true) IS DISTINCT FROM '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator create reel';
    END IF;

    -- Operator cannot publish reel targeting unpublished store.
    IF content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444402', v_other_store_id, 'store', v_other_store_id, 'ريل متجر غير منشور', NULL, v_mp4, v_sha, NULL, NULL, 'rights', true, 10, NULL, NULL, true) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 when publishing reel for unpublished store';
    END IF;

    -- Operator creates & publishes central reel for eligible published store.
    v_res := content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444403', v_store_id, 'store', v_store_id, 'ريل المنصة المركزي', 'وصف قصير', v_mp4, v_sha, NULL, NULL, 'platform-rights-1', true, 10, NULL, NULL, true);
    IF (v_res->>'status') IS DISTINCT FROM 'published' OR (v_res->>'origin') IS DISTINCT FROM 'operator' OR (v_res->>'destinationEligible')::boolean IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unexpected operator reel result: %', v_res;
    END IF;
    v_op_reel_id := (v_res->>'id')::bigint;
    IF content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444403', v_store_id, 'store', v_store_id,
        'ريل المنصة المركزي', 'وصف مختلف', v_mp4, v_sha, NULL, NULL, 'platform-rights-1', true, 10, NULL, NULL, true)
        IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'changed operator creation intent accepted on replay';
    END IF;

    -- Public list includes the published reel.
    v_res := content.list_published_reels(ARRAY['store','product','offer','reservation_offer'],20);
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res) e WHERE (e->>'id')::bigint = v_op_reel_id) THEN
        RAISE EXCEPTION 'expected public reels to include %', v_op_reel_id;
    END IF;

    -- Merchant cross-store access blocked with 403.
    IF content.merchant_list_store_reels(v_other_subject, v_store_id) IS DISTINCT FROM '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for cross-store reel list';
    END IF;

    -- Establish an eligible offer in another Store before checking ownership.
    IF merchants.save_categorized_draft(v_other_subject, v_other_store_id, 1, 'متجر غير منشور',
        'مدينة اختبار', 'شارع اختبار', v_cat_id, 'submitted') IS DISTINCT FROM 2
       OR merchants.review_submission(v_op_subject, v_other_store_id, 2, 'publish', '') IS DISTINCT FROM 3 THEN
        RAISE EXCEPTION 'foreign Store setup failed';
    END IF;
    SELECT id INTO v_product_cat_id FROM catalog.product_categories WHERE active LIMIT 1;
    IF v_product_cat_id IS NULL THEN
        v_res := catalog.manage_product_category(v_op_subject, 'create', 0, gen_random_uuid(), NULL,
          jsonb_build_object('nameAr','تصنيف اختبار الريلز','nameEn','Reel test','aliases','[]'::jsonb,
            'active',true,'parentId',NULL,'sortOrder',20,'icon','grid'));
        v_product_cat_id := (v_res->>'id')::bigint;
    END IF;
    v_res := catalog.create_categorized_public_product(v_op_subject, gen_random_uuid(),
      v_product_cat_id, 'منتج اختبار الريلز', '', 'عبوة', '{}'::jsonb, '');
    v_res := catalog.create_catalogue_offer(v_other_subject, v_other_store_id,
      (v_res->>'variantId')::bigint, gen_random_uuid(), 'عبوة', 500, 'YER', 25, true);
    v_foreign_offer_id := (v_res->>'itemId')::bigint;
    IF v_foreign_offer_id IS NULL OR NOT content.reel_destination_eligible(v_other_store_id, 'offer', v_foreign_offer_id) THEN
        RAISE EXCEPTION 'foreign offer setup failed: %', v_res;
    END IF;
    IF content.merchant_submit_store_reel(v_merch_subject, v_store_id, '44444444-4444-4444-8444-444444444405', 'offer', v_foreign_offer_id, 'ريل غير صالح', NULL, v_mp4, v_sha, NULL, NULL, 'merchant-rights-1', true) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'foreign offer destination accepted';
    END IF;

    -- Merchant submission stays pending_review and hidden from public.
    v_res := content.merchant_submit_store_reel(v_merch_subject, v_store_id, '44444444-4444-4444-8444-444444444404', 'store', v_store_id, 'ريل التاجر قيد المراجعة', NULL, v_mp4, v_sha, NULL, NULL, 'merchant-rights-1', true);
    IF (v_res->>'status') IS DISTINCT FROM 'pending_review' OR (v_res->>'origin') IS DISTINCT FROM 'merchant' THEN
        RAISE EXCEPTION 'expected pending_review merchant reel: %', v_res;
    END IF;
    v_merch_reel_id := (v_res->>'id')::bigint;

    v_res := content.operator_list_service_reels(v_op_subject,'shopping',NULL,50,NULL);
    IF NOT EXISTS(SELECT FROM jsonb_array_elements(v_res) e WHERE (e->>'id')::bigint=v_merch_reel_id) OR
       EXISTS(SELECT FROM jsonb_array_elements(v_res) e WHERE e->>'targetType'='reservation_offer') OR
       content.operator_list_service_reels(v_merch_subject,'shopping',NULL,50,NULL)<>'403'::jsonb OR
       content.operator_list_service_reels(v_op_subject,'unknown',NULL,50,NULL)<>'400'::jsonb THEN
       RAISE EXCEPTION 'Service Reel scope or authorization failed';
    END IF;

    v_res := content.operator_list_reels(v_op_subject, NULL, 1);
    IF jsonb_array_length(v_res) IS DISTINCT FROM 1 OR (v_res->0->>'id')::bigint IS DISTINCT FROM v_merch_reel_id THEN
        RAISE EXCEPTION 'expected latest reel on first page: %', v_res;
    END IF;
    v_res := content.operator_list_reels(v_op_subject, NULL, 1, v_merch_reel_id);
    IF jsonb_array_length(v_res) IS DISTINCT FROM 1 OR (v_res->0->>'id')::bigint IS DISTINCT FROM v_op_reel_id THEN
        RAISE EXCEPTION 'expected older reel on next page: %', v_res;
    END IF;
    IF content.operator_list_reels(v_op_subject, NULL, 1, 0) IS DISTINCT FROM '400'::jsonb THEN
        RAISE EXCEPTION 'expected invalid cursor rejection';
    END IF;

    IF EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(ARRAY['store','product','offer','reservation_offer'],20)) e WHERE (e->>'id')::bigint = v_merch_reel_id) THEN
        RAISE EXCEPTION 'pending_review merchant reel must not be public';
    END IF;

    -- Operator rejection requires non-empty note.
    IF content.operator_review_reel(v_op_subject, v_merch_reel_id, 1, 'reject', '   ', NULL, NULL, NULL) IS DISTINCT FROM '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 when rejecting reel without note';
    END IF;
    v_res := content.operator_review_reel(v_op_subject, v_merch_reel_id, 1, 'reject', 'يرجى تحسين جودة الإضاءة', NULL, NULL, NULL);
    IF (v_res->>'status') IS DISTINCT FROM 'rejected' OR (v_res->>'revision')::integer IS DISTINCT FROM 2 THEN
        RAISE EXCEPTION 'expected rejected reel rev 2: %', v_res;
    END IF;

    -- Stale revision returns 409.
    IF content.operator_review_reel(v_op_subject, v_merch_reel_id, 1, 'publish', NULL, NULL, NULL, NULL) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on stale revision';
    END IF;

    -- Operator take_down removes reel from public feed and media endpoint.
    v_res := content.operator_review_reel(v_op_subject, v_op_reel_id, 1, 'take_down', 'إيقاف مؤقت', NULL, NULL, NULL);
    IF (v_res->>'status') IS DISTINCT FROM 'taken_down' THEN
        RAISE EXCEPTION 'expected taken_down status: %', v_res;
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(ARRAY['store','product','offer','reservation_offer'],20)) e WHERE (e->>'id')::bigint = v_op_reel_id) THEN
        RAISE EXCEPTION 'taken_down reel must not appear publicly';
    END IF;
    IF content.get_published_reel_media(v_op_reel_id, 'video', v_sha) IS NOT NULL THEN
        RAISE EXCEPTION 'taken_down reel media must not be publicly accessible';
    END IF;

    -- Reservation offers retain a distinct target identity and are gated by Reservations.
    v_res := merchants.manage_discovery_category(v_op_subject, 0, gen_random_uuid(), NULL,
        jsonb_build_object('nameAr', 'تصنيف حجز للريل', 'destination', 'reservations', 'icon', 'home', 'sortOrder', 91, 'active', true));
    v_reservation_category_id := (v_res->>'id')::bigint;
    v_res := merchants.assign_store_reservation_category(v_op_subject, v_store_id, 0, v_reservation_category_id);
    IF (v_res->>'categoryId')::bigint IS DISTINCT FROM v_reservation_category_id THEN
        RAISE EXCEPTION 'reservation category assignment failed: %', v_res;
    END IF;
    v_res := reservations.create_offer(v_merch_subject, v_store_id, v_reservation_offer_command,
        jsonb_build_object('requestId', v_reservation_offer_command, 'title', 'إقامة للريل', 'description', 'عرض حجز تجريبي',
          'terms', 'الشروط الحالية', 'categoryId', v_reservation_category_id, 'mode', 'date_range',
          'appointmentDurationMinutes', NULL, 'priceUnit', 'day', 'unitPriceMinor', 1250, 'currency', 'YER',
          'capacity', 2, 'state', 'published'));
    v_reservation_offer_id := (v_res->>'id')::bigint;
    IF v_reservation_offer_id IS NULL OR NOT reservations.public_banner_offer_eligible(v_store_id, v_reservation_offer_id) THEN
        RAISE EXCEPTION 'reservation offer was not eligible: %', v_res;
    END IF;
    v_res := content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444407',
        v_store_id, 'reservation_offer', v_reservation_offer_id, 'ريل عرض الحجز', NULL, v_mp4, v_sha,
        NULL, NULL, 'platform-rights-reservation', true, 20, NULL, NULL, true);
    IF (v_res->>'status') IS DISTINCT FROM 'published' OR (v_res->>'destinationEligible')::boolean IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'reservation Reel did not publish with eligible pair: %', v_res;
    END IF;
    v_reservation_reel_id := (v_res->>'id')::bigint;
    v_res := content.operator_list_service_reels(v_op_subject,'reservations',NULL,50,NULL);
    IF NOT EXISTS(SELECT FROM jsonb_array_elements(v_res) e WHERE (e->>'id')::bigint=v_reservation_reel_id) OR
       EXISTS(SELECT FROM jsonb_array_elements(v_res) e WHERE e->>'targetType'<>'reservation_offer') THEN
        RAISE EXCEPTION 'Reservation Reel scope failed: %',v_res;
    END IF;
    v_res := content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444407',
        v_store_id, 'reservation_offer', v_reservation_offer_id, 'ريل عرض الحجز', NULL, v_mp4, v_sha,
        NULL, NULL, 'platform-rights-reservation', true, 20, NULL, NULL, true);
    IF (v_res->>'id')::bigint IS DISTINCT FROM v_reservation_reel_id OR
       (SELECT count(*) FROM content.discovery_reels WHERE request_id = '44444444-4444-4444-8444-444444444407') <> 1 THEN
        RAISE EXCEPTION 'reservation Reel idempotent replay changed identity or duplicated content';
    END IF;
    v_res := content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444409',
        v_store_id, 'reservation_offer', v_reservation_offer_id, 'مسودة عرض الحجز', NULL, v_mp4, v_sha,
        NULL, NULL, 'platform-rights-reservation', true, 21, NULL, NULL, false);
    IF (v_res->>'status') IS DISTINCT FROM 'draft' THEN
        RAISE EXCEPTION 'reservation Reel draft creation failed: %', v_res;
    END IF;
    v_reservation_draft_reel_id := (v_res->>'id')::bigint;
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(ARRAY['store','product','offer','reservation_offer'],20)) e
        WHERE (e->>'id')::bigint = v_reservation_reel_id AND e->>'targetType' = 'reservation_offer' AND
              (e->>'storeId')::bigint = v_store_id AND (e->>'targetId')::bigint = v_reservation_offer_id) THEN
        RAISE EXCEPTION 'public Reel omitted exact reservation pair';
    END IF;
    IF content.get_published_reel_media(v_reservation_reel_id, 'video', v_sha) IS DISTINCT FROM v_mp4 THEN
        RAISE EXCEPTION 'eligible reservation Reel media unavailable';
    END IF;
    IF content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444408',
        v_other_store_id, 'reservation_offer', v_reservation_offer_id, 'ريل متجر آخر', NULL, v_mp4, v_sha,
        NULL, NULL, 'platform-rights-reservation', true, 20, NULL, NULL, true) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'cross-Store reservation pair accepted';
    END IF;
    v_pause_result := reservations.update_offer(v_merch_subject, v_store_id, v_reservation_offer_id, v_pause_command,
        jsonb_build_object('requestId', v_pause_command, 'expectedRevision', '1',
          'title', 'إقامة للريل', 'description', 'عرض حجز تجريبي', 'terms', 'الشروط الحالية',
          'categoryId', v_reservation_category_id, 'mode', 'date_range', 'appointmentDurationMinutes', NULL,
          'priceUnit', 'day', 'unitPriceMinor', 1250, 'currency', 'YER', 'capacity', 2, 'state', 'paused'));
    IF v_pause_result->>'state' IS DISTINCT FROM 'paused' THEN
        RAISE EXCEPTION 'reservation offer pause failed: %', v_pause_result;
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(ARRAY['store','product','offer','reservation_offer'],20)) e WHERE (e->>'id')::bigint = v_reservation_reel_id) OR
       content.get_published_reel_media(v_reservation_reel_id, 'video', v_sha) IS NOT NULL THEN
        RAISE EXCEPTION 'ineligible reservation Reel remained publicly available';
    END IF;
    IF content.operator_review_reel(v_op_subject, v_reservation_draft_reel_id, 1, 'publish', NULL, NULL, NULL, NULL) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'ineligible reservation Reel draft was published';
    END IF;
    v_pause_result := reservations.update_offer(v_merch_subject, v_store_id, v_reservation_offer_id, '44444444-4444-4444-8444-444444444410',
        jsonb_build_object('requestId', '44444444-4444-4444-8444-444444444410', 'expectedRevision', '2',
          'title', 'إقامة للريل', 'description', 'عرض حجز تجريبي', 'terms', 'الشروط الحالية',
          'categoryId', v_reservation_category_id, 'mode', 'date_range', 'appointmentDurationMinutes', NULL,
          'priceUnit', 'day', 'unitPriceMinor', 1250, 'currency', 'YER', 'capacity', 2, 'state', 'published'));
    IF v_pause_result->>'state' IS DISTINCT FROM 'published' THEN
        RAISE EXCEPTION 'reservation offer restoration failed: %', v_pause_result;
    END IF;
    FOR v_bulk_reel_index IN 1..21 LOOP
        v_res := content.operator_create_reel(v_op_subject,
            ('55555555-5555-4555-8555-' || lpad(v_bulk_reel_index::text, 12, '0'))::uuid,
            v_store_id, 'store', v_store_id, 'ريل متجر إضافي ' || v_bulk_reel_index, NULL,
            v_mp4, v_sha, NULL, NULL, 'platform-rights-bulk', true, 0, NULL, NULL, true);
        IF v_res->>'status' IS DISTINCT FROM 'published' THEN
            RAISE EXCEPTION 'bulk non-reservation Reel % failed: %', v_bulk_reel_index, v_res;
        END IF;
    END LOOP;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(ARRAY['store','product','offer'],20)) e WHERE (e->>'id')::bigint = v_reservation_reel_id) OR
       NOT EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(ARRAY['reservation_offer'],20)) e WHERE (e->>'id')::bigint = v_reservation_reel_id) OR
       NOT EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(ARRAY['reservation_offer'],1)) e WHERE (e->>'id')::bigint = v_reservation_reel_id) OR
       EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(ARRAY['store','product','offer','reservation_offer'],20)) e WHERE (e->>'id')::bigint = v_reservation_reel_id) OR
       content.get_published_reel_media(v_reservation_reel_id, 'video', v_sha) IS DISTINCT FROM v_mp4 THEN
        RAISE EXCEPTION 'restored reservation Reel did not return to public feed and media';
    END IF;
    v_res := content.operator_review_reel(v_op_subject, v_reservation_draft_reel_id, 1, 'publish', NULL, NULL, NULL, NULL);
    IF (v_res->>'status') IS DISTINCT FROM 'published' OR (v_res->>'destinationEligible')::boolean IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'eligible reservation Reel draft did not publish after restoration: %', v_res;
    END IF;

    RAISE NOTICE 'PASS discovery_reels_verify';
END;
$$;

ROLLBACK;
