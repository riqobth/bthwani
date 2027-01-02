-- Publish local synthetic banners and a Reel for eligible booking offers.
DO $$
DECLARE
    operator_subject uuid;
    item record;
    store_id bigint;
    offer_id bigint;
    banner_result jsonb;
    image_result jsonb;
    updated_result jsonb;
    created_reel jsonb;
    reel_video bytea := decode('__BTHWANI_DEMO_RESERVATION_REEL_BASE64__', 'base64');
BEGIN
    SELECT provider_subject INTO STRICT operator_subject
    FROM identity.identity_links
    JOIN operators.operators USING (person_id)
    WHERE person_id = 5 AND state = 'active';

    FOR item IN SELECT * FROM (VALUES
        ('00000000-0000-4000-8000-00000000d5a2'::uuid,
         '00000000-0000-4000-8000-00000000d5a3'::uuid,
         '00000000-0000-4000-8000-00000000d5c1'::uuid,
         'إقامة عائلية في شاليه صنعاء', 'اكتشف الإقامة التجريبية في صنعاء',
         '__BTHWANI_DEMO_RESERVATION_CHALET_BANNER_BASE64__', 10),
        ('00000000-0000-4000-8000-00000000d5a4'::uuid,
         '00000000-0000-4000-8000-00000000d5a5'::uuid,
         '00000000-0000-4000-8000-00000000d5c2'::uuid,
         'غرفة فندقية في صنعاء', 'تصفح عرض الإقامة الفندقية التجريبي',
         '__BTHWANI_DEMO_RESERVATION_HOTEL_BANNER_BASE64__', 20)
    ) AS scenarios(store_request, offer_request, banner_request, title, subtitle, image_data, sort_order)
    LOOP
        IF EXISTS (SELECT FROM content.banner_creations WHERE request_id = item.banner_request) THEN
            CONTINUE;
        END IF;

        SELECT draft.store_id INTO STRICT store_id
        FROM merchants.store_drafts draft WHERE draft.request_id = item.store_request;
        SELECT (response->>'id')::bigint INTO STRICT offer_id
        FROM reservations.command_receipts
        WHERE request_id = item.offer_request AND operation = 'create_offer';

        banner_result := content.operator_create_banner(
            operator_subject, item.banner_request, 'reservations', item.title, item.subtitle,
            'التفاصيل والحجز', jsonb_build_object('kind','reservation_offer','storeId',store_id,'offerId',offer_id),
            'highlight', 'draft', item.sort_order);
        IF banner_result->>'outcome' <> 'created' THEN
            RAISE EXCEPTION 'Synthetic reservation banner creation failed: %', banner_result;
        END IF;

        image_result := content.set_operator_banner_image(
            (banner_result->'banner'->>'id')::bigint,
            (banner_result->'banner'->>'revision')::bigint,
            decode(item.image_data, 'base64'), item.title,
            'BTHWANI-generated synthetic local development artwork', operator_subject);
        IF image_result->>'revision' IS NULL THEN
            RAISE EXCEPTION 'Synthetic reservation banner image failed: %', image_result;
        END IF;

        updated_result := content.operator_update_banner(
            (image_result->>'id')::bigint, (image_result->>'revision')::bigint, 'reservations',
            item.title, item.subtitle, 'التفاصيل والحجز',
            jsonb_build_object('kind','reservation_offer','storeId',store_id,'offerId',offer_id),
            'highlight', 'published', item.sort_order);
        IF updated_result->>'outcome' <> 'updated' THEN
            RAISE EXCEPTION 'Synthetic reservation banner publication failed: %', updated_result;
        END IF;
    END LOOP;

    SELECT draft.store_id INTO STRICT store_id
    FROM merchants.store_drafts draft WHERE draft.request_id = '00000000-0000-4000-8000-00000000d5a2';
    SELECT (response->>'id')::bigint INTO STRICT offer_id
    FROM reservations.command_receipts
    WHERE request_id = '00000000-0000-4000-8000-00000000d5a3' AND operation = 'create_offer';

    created_reel := content.operator_create_reel(
        operator_subject, '00000000-0000-4000-8000-00000000d5d1', store_id,
        'reservation_offer', offer_id, 'جولة في إقامة شاليه صنعاء',
        'فيديو توضيحي اصطناعي قصير لعرض الحجز المحلي.', reel_video, encode(sha256(reel_video), 'hex'),
        NULL, NULL, 'BTHWANI-generated synthetic local development reel', true,
        10, NULL, NULL, true);
    IF created_reel->>'status' <> 'published' OR created_reel->>'destinationEligible' <> 'true' THEN
        RAISE EXCEPTION 'Synthetic reservation Reel was not published for an eligible offer: %', created_reel;
    END IF;
END;
$$;
