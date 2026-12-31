-- Prepare idempotent fictional booking-only and combined shopping+booking scenarios
-- through their owning domain operations. Replays preserve later Operator/Merchant decisions.
DO $$
DECLARE
    merchant uuid;
    reviewer uuid;
    store_category bigint;
    reservation_root_category bigint;
    stay_category bigint;
    photo_category bigint;
    chalet_store bigint;
    hotel_store bigint;
    photo_store bigint;
    resort_store bigint;
    assigned_category bigint;
    assignment jsonb;
    category_result jsonb;
    offer_result jsonb;
    -- Deterministic request IDs
    reservation_root_cmd uuid := '00000000-0000-4000-8000-00000000d5ab';
    stay_cat_cmd uuid := '00000000-0000-4000-8000-00000000d5a1';
    chalet_store_cmd uuid := '00000000-0000-4000-8000-00000000d5a2';
    chalet_offer_cmd uuid := '00000000-0000-4000-8000-00000000d5a3';
    hotel_store_cmd uuid := '00000000-0000-4000-8000-00000000d5a4';
    hotel_offer_cmd uuid := '00000000-0000-4000-8000-00000000d5a5';
    photo_cat_cmd uuid := '00000000-0000-4000-8000-00000000d5a6';
    photo_store_cmd uuid := '00000000-0000-4000-8000-00000000d5a7';
    photo_offer_cmd uuid := '00000000-0000-4000-8000-00000000d5a8';
    resort_store_cmd uuid := '00000000-0000-4000-8000-00000000d5a9';
    resort_offer_cmd uuid := '00000000-0000-4000-8000-00000000d5aa';
BEGIN
    SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
    SELECT l.provider_subject INTO STRICT reviewer FROM identity.identity_links l
      JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;

    -- 1. Reservation hierarchy: one main category with bookable children
    SELECT (receipt->>'id')::bigint INTO reservation_root_category
    FROM merchants.discovery_category_creations WHERE request_id=reservation_root_cmd;
    IF reservation_root_category IS NULL THEN
        SELECT id INTO reservation_root_category FROM merchants.discovery_categories
        WHERE name_ar='الخدمات التجريبية للحجوزات' AND destination='reservations' AND parent_id IS NULL AND active
        ORDER BY id LIMIT 1;
    END IF;
    IF reservation_root_category IS NULL THEN
        category_result := merchants.manage_discovery_category(reviewer,0,reservation_root_cmd,NULL,
          jsonb_build_object('nameAr','الخدمات التجريبية للحجوزات','destination','reservations',
            'icon','home','sortOrder',88,'active',true,'parentId',NULL));
        IF jsonb_typeof(category_result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic reservation parent category failed'; END IF;
        reservation_root_category := (category_result->>'id')::bigint;
    END IF;

    SELECT (receipt->>'id')::bigint INTO stay_category
    FROM merchants.discovery_category_creations WHERE request_id=stay_cat_cmd;
    IF stay_category IS NULL THEN
        SELECT id INTO stay_category FROM merchants.discovery_categories
        WHERE name_ar='أماكن الإقامة التجريبية' AND destination='reservations' AND active
        ORDER BY id LIMIT 1;
    END IF;
    IF stay_category IS NULL THEN
        category_result := merchants.manage_discovery_category(reviewer,0,stay_cat_cmd,NULL,
          jsonb_build_object('nameAr','أماكن الإقامة التجريبية','destination','reservations',
            'icon','home','sortOrder',90,'active',true,'parentId',reservation_root_category));
        IF jsonb_typeof(category_result) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Synthetic stay reservation category failed';
        END IF;
        stay_category := (category_result->>'id')::bigint;
    END IF;

    SELECT (receipt->>'id')::bigint INTO photo_category
    FROM merchants.discovery_category_creations WHERE request_id=photo_cat_cmd;
    IF photo_category IS NULL THEN
        SELECT id INTO photo_category FROM merchants.discovery_categories
        WHERE name_ar='التصوير والمواعيد التجريبية' AND destination='reservations' AND active
        ORDER BY id LIMIT 1;
    END IF;
    IF photo_category IS NULL THEN
        category_result := merchants.manage_discovery_category(reviewer,0,photo_cat_cmd,NULL,
          jsonb_build_object('nameAr','التصوير والمواعيد التجريبية','destination','reservations',
            'icon','camera','sortOrder',91,'active',true,'parentId',reservation_root_category));
        IF jsonb_typeof(category_result) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Synthetic photography reservation category failed';
        END IF;
        photo_category := (category_result->>'id')::bigint;
    END IF;

    -- 2. Booking-only chalet (capacity 1, date_range) registered directly with reservations category
    SELECT store_id INTO chalet_store FROM merchants.store_drafts WHERE request_id=chalet_store_cmd;
    IF chalet_store IS NULL THEN
        chalet_store := merchants.create_draft(merchant,chalet_store_cmd,'شاليه التجربة');
        IF chalet_store <= 0 OR merchants.save_categorized_draft(merchant,chalet_store,1,'شاليه التجربة',
          'صنعاء','عنوان تجريبي لمنطقة الإقامة',stay_category,'submitted') <> 2 OR
          merchants.review_submission(reviewer,chalet_store,2,'publish','') <> 3 THEN
            RAISE EXCEPTION 'Synthetic booking-only chalet publication failed';
        END IF;
    END IF;
    IF EXISTS (SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
      WHERE o.store_id=chalet_store AND m.person_id=1) THEN
        offer_result := reservations.create_offer(merchant,chalet_store,chalet_offer_cmd,jsonb_build_object(
          'requestId',chalet_offer_cmd,'title','إقامة تجريبية في شاليه صنعاء',
          'description','عرض محلي خيالي لاختبار الحجز اليومي بسعة وحدة واحدة.',
          'terms','يتطلب الحجز موافقة التاجر. لا يوجد دفع عند إرسال الطلب.',
          'categoryId',stay_category,'mode','date_range','appointmentDurationMinutes',NULL,
          'priceUnit','day','unitPriceMinor',4500000,'currency','YER','capacity',1,'state','published'));
        IF jsonb_typeof(offer_result) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Synthetic chalet offer failed';
        END IF;
    END IF;

    -- 3. Booking-only hotel (capacity 3, date_range)
    SELECT store_id INTO hotel_store FROM merchants.store_drafts WHERE request_id=hotel_store_cmd;
    IF hotel_store IS NULL THEN
        hotel_store := merchants.create_draft(merchant,hotel_store_cmd,'فندق التجربة');
        IF hotel_store <= 0 OR merchants.save_categorized_draft(merchant,hotel_store,1,'فندق التجربة',
          'صنعاء','شارع تجريبي للفندق',stay_category,'submitted') <> 2 OR
          merchants.review_submission(reviewer,hotel_store,2,'publish','') <> 3 THEN
            RAISE EXCEPTION 'Synthetic booking-only hotel publication failed';
        END IF;
    END IF;
    IF EXISTS (SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
      WHERE o.store_id=hotel_store AND m.person_id=1) THEN
        offer_result := reservations.create_offer(merchant,hotel_store,hotel_offer_cmd,jsonb_build_object(
          'requestId',hotel_offer_cmd,'title','غرفة فندقية تجريبية',
          'description','عرض محلي خيالي لاختبار حجز الوحدات المتعددة.',
          'terms','يتطلب الحجز موافقة التاجر. لا يوجد دفع عند إرسال الطلب.',
          'categoryId',stay_category,'mode','date_range','appointmentDurationMinutes',NULL,
          'priceUnit','day','unitPriceMinor',2800000,'currency','YER','capacity',3,'state','published'));
        IF jsonb_typeof(offer_result) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Synthetic hotel offer failed';
        END IF;
    END IF;

    -- 4. Booking-only photographer (capacity 1, appointment 60 min)
    SELECT store_id INTO photo_store FROM merchants.store_drafts WHERE request_id=photo_store_cmd;
    IF photo_store IS NULL THEN
        photo_store := merchants.create_draft(merchant,photo_store_cmd,'استوديو التصوير التجريبي');
        IF photo_store <= 0 OR merchants.save_categorized_draft(merchant,photo_store,1,'استوديو التصوير التجريبي',
          'صنعاء','عنوان تجريبي لاستوديو التصوير',photo_category,'submitted') <> 2 OR
          merchants.review_submission(reviewer,photo_store,2,'publish','') <> 3 THEN
            RAISE EXCEPTION 'Synthetic booking-only photography studio publication failed';
        END IF;
    END IF;
    IF EXISTS (SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
      WHERE o.store_id=photo_store AND m.person_id=1) THEN
        offer_result := reservations.create_offer(merchant,photo_store,photo_offer_cmd,jsonb_build_object(
          'requestId',photo_offer_cmd,'title','جلسة تصوير تجريبية',
          'description','عرض محلي خيالي لاختبار حجز الموعد بالمدة.',
          'terms','يتطلب الحجز موافقة التاجر. لا يوجد دفع عند إرسال الطلب.',
          'categoryId',photo_category,'mode','appointment','appointmentDurationMinutes',60,
          'priceUnit','hour','unitPriceMinor',1500000,'currency','YER','capacity',1,'state','published'));
        IF jsonb_typeof(offer_result) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'Synthetic photography offer failed';
        END IF;
    END IF;

    -- 5. Optional combined shopping + booking resort
    SELECT id INTO store_category FROM merchants.discovery_categories
    WHERE destination='stores' AND active ORDER BY sort_order,id LIMIT 1;
    IF store_category IS NOT NULL THEN
        SELECT store_id INTO resort_store FROM merchants.store_drafts WHERE request_id=resort_store_cmd;
        IF resort_store IS NULL THEN
            resort_store := merchants.create_draft(merchant,resort_store_cmd,'منتجع التسوق والإقامة التجريبي');
            IF resort_store <= 0 OR merchants.save_categorized_draft(merchant,resort_store,1,'منتجع التسوق والإقامة التجريبي',
              'صنعاء','عنوان تجريبي للمنتجع المشترك',store_category,'submitted') <> 2 OR
              merchants.review_submission(reviewer,resort_store,2,'publish','') <> 3 THEN
                RAISE EXCEPTION 'Synthetic combined resort publication failed';
            END IF;
        END IF;
        IF EXISTS (SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id
          WHERE o.store_id=resort_store AND m.person_id=1) THEN
            SELECT category_id INTO assigned_category FROM merchants.store_reservation_categories WHERE store_id=resort_store;
            IF NOT FOUND THEN
                assignment := merchants.assign_store_reservation_category(reviewer,resort_store,0,stay_category);
                IF assignment->>'categoryId' IS DISTINCT FROM stay_category::text THEN
                    RAISE EXCEPTION 'Synthetic combined resort reservation category assignment failed';
                END IF;
            ELSIF assigned_category IS DISTINCT FROM stay_category THEN
                RETURN;
            END IF;
            offer_result := reservations.create_offer(merchant,resort_store,resort_offer_cmd,jsonb_build_object(
              'requestId',resort_offer_cmd,'title','إقامة عائلية في المنتجع التجريبي',
              'description','عرض محلي خيالي لمتجر يجمع التسوق والحجوزات.',
              'terms','يتطلب الحجز موافقة التاجر. لا يوجد دفع عند إرسال الطلب.',
              'categoryId',stay_category,'mode','date_range','appointmentDurationMinutes',NULL,
              'priceUnit','day','unitPriceMinor',5500000,'currency','YER','capacity',2,'state','published'));
            IF jsonb_typeof(offer_result) IS DISTINCT FROM 'object' THEN
                RAISE EXCEPTION 'Synthetic combined resort offer failed';
            END IF;
        END IF;
    END IF;
END;
$$;
