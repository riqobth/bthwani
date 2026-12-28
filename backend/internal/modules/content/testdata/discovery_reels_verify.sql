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
    v_mp4 bytea := E'\\x000000186674797069736f6d0000020069736f6d69736f32';
    v_sha text := encode(sha256(E'\\x000000186674797069736f6d0000020069736f6d69736f32'), 'hex');
    v_res jsonb;
    v_op_reel_id bigint;
    v_merch_reel_id bigint;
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
    IF content.operator_list_reels(v_merch_subject, NULL, 50) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator list reels';
    END IF;
    IF content.operator_create_reel(v_merch_subject, '44444444-4444-4444-8444-444444444401', v_store_id, 'store', v_store_id, 'ريل غير مصرح', NULL, v_mp4, v_sha, NULL, NULL, 'rights', true, 10, NULL, NULL, true) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for non-operator create reel';
    END IF;

    -- Operator cannot publish reel targeting unpublished store.
    IF content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444402', v_other_store_id, 'store', v_other_store_id, 'ريل متجر غير منشور', NULL, v_mp4, v_sha, NULL, NULL, 'rights', true, 10, NULL, NULL, true) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 when publishing reel for unpublished store';
    END IF;

    -- Operator creates & publishes central reel for eligible published store.
    v_res := content.operator_create_reel(v_op_subject, '44444444-4444-4444-8444-444444444403', v_store_id, 'store', v_store_id, 'ريل المنصة المركزي', 'وصف قصير', v_mp4, v_sha, NULL, NULL, 'platform-rights-1', true, 10, NULL, NULL, true);
    IF (v_res->>'status') <> 'published' OR (v_res->>'origin') <> 'operator' OR (v_res->>'destinationEligible')::boolean IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'unexpected operator reel result: %', v_res;
    END IF;
    v_op_reel_id := (v_res->>'id')::bigint;

    -- Public list includes the published reel.
    v_res := content.list_published_reels(20);
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res) e WHERE (e->>'id')::bigint = v_op_reel_id) THEN
        RAISE EXCEPTION 'expected public reels to include %', v_op_reel_id;
    END IF;

    -- Merchant cross-store access blocked with 403.
    IF content.merchant_list_store_reels(v_other_subject, v_store_id) <> '403'::jsonb THEN
        RAISE EXCEPTION 'expected 403 for cross-store reel list';
    END IF;

    -- Merchant submission stays pending_review and hidden from public.
    v_res := content.merchant_submit_store_reel(v_merch_subject, v_store_id, '44444444-4444-4444-8444-444444444404', 'store', v_store_id, 'ريل التاجر قيد المراجعة', NULL, v_mp4, v_sha, NULL, NULL, 'merchant-rights-1', true);
    IF (v_res->>'status') <> 'pending_review' OR (v_res->>'origin') <> 'merchant' THEN
        RAISE EXCEPTION 'expected pending_review merchant reel: %', v_res;
    END IF;
    v_merch_reel_id := (v_res->>'id')::bigint;

    IF EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(20)) e WHERE (e->>'id')::bigint = v_merch_reel_id) THEN
        RAISE EXCEPTION 'pending_review merchant reel must not be public';
    END IF;

    -- Operator rejection requires non-empty note.
    IF content.operator_review_reel(v_op_subject, v_merch_reel_id, 1, 'reject', '   ', NULL, NULL, NULL) <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 when rejecting reel without note';
    END IF;
    v_res := content.operator_review_reel(v_op_subject, v_merch_reel_id, 1, 'reject', 'يرجى تحسين جودة الإضاءة', NULL, NULL, NULL);
    IF (v_res->>'status') <> 'rejected' OR (v_res->>'revision')::integer <> 2 THEN
        RAISE EXCEPTION 'expected rejected reel rev 2: %', v_res;
    END IF;

    -- Stale revision returns 409.
    IF content.operator_review_reel(v_op_subject, v_merch_reel_id, 1, 'publish', NULL, NULL, NULL, NULL) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on stale revision';
    END IF;

    -- Operator take_down removes reel from public feed and media endpoint.
    v_res := content.operator_review_reel(v_op_subject, v_op_reel_id, 1, 'take_down', 'إيقاف مؤقت', NULL, NULL, NULL);
    IF (v_res->>'status') <> 'taken_down' THEN
        RAISE EXCEPTION 'expected taken_down status: %', v_res;
    END IF;
    IF EXISTS (SELECT 1 FROM jsonb_array_elements(content.list_published_reels(20)) e WHERE (e->>'id')::bigint = v_op_reel_id) THEN
        RAISE EXCEPTION 'taken_down reel must not appear publicly';
    END IF;
    IF content.get_published_reel_media(v_op_reel_id, 'video', v_sha) IS NOT NULL THEN
        RAISE EXCEPTION 'taken_down reel media must not be publicly accessible';
    END IF;

    RAISE NOTICE 'PASS discovery_reels_verify';
END;
$$;

ROLLBACK;
