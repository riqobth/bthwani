BEGIN;
INSERT INTO identity.people(id) VALUES (900000000101),(900000000102),(900000000103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('11111111-1111-4111-8111-111111111101',900000000101),
 ('22222222-2222-4222-8222-222222222202',900000000102),
 ('33333333-3333-4333-8333-333333333303',900000000103);
INSERT INTO operators.operators(id,person_id,state) VALUES (900000000103,900000000103,'active');
-- Categories are Operator-owned and are absent in a freshly migrated database.
SELECT catalog.manage_product_category(
 '33333333-3333-4333-8333-333333333303','create',0,
 '00000000-0000-4000-8000-000000000103',NULL,
 '{"nameAr":"تصنيف الإعلانات التجريبي","nameEn":"Synthetic listings","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}'::jsonb);
INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
VALUES (900000000109,'YE','Synthetic classified city',true,1,900000000101);
SET ROLE scope_runtime;
DO $$
DECLARE
    seller_sub uuid := '11111111-1111-4111-8111-111111111101';
    buyer_sub uuid := '22222222-2222-4222-8222-222222222202';
    op_sub uuid := '33333333-3333-4333-8333-333333333303';
    cat_id bigint;
    city_id bigint;
    created jsonb;
    listing_id bigint;
    rev bigint;
    pub jsonb;
    contact jsonb;
    rep jsonb;
    rep_id bigint;
    decided jsonb;
    updated jsonb;
    page jsonb;
BEGIN
    SELECT (c->>'id')::bigint INTO cat_id FROM jsonb_array_elements(classifieds.public_categories()) c LIMIT 1;
    IF cat_id IS NULL THEN
        RAISE EXCEPTION 'expected at least one active catalog category';
    END IF;
    SELECT id INTO city_id FROM geography.public_cities LIMIT 1;
    IF city_id IS NULL THEN
        RAISE EXCEPTION 'expected at least one active public city';
    END IF;

    -- Create and submit listing
    created := classifieds.save_listing(
        seller_sub,
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1',
        NULL,
        NULL,
        jsonb_build_object(
            'categoryId', cat_id,
            'cityId', city_id,
            'title', 'هاتف مستعمل بحالة ممتازة',
            'description', 'استخدام خفيف مع العلبة',
            'priceMinor', 50000,
            'currency', 'YER',
            'condition', 'used',
            'contactPhone', '+967771234567',
            'allowPhone', true,
            'allowSms', false,
            'allowWhatsapp', true,
            'submit', true
        )
    );
    listing_id := (created->>'id')::bigint;
    rev := (created->>'revision')::bigint;
    IF created->>'state' <> 'pending_review' THEN
        RAISE EXCEPTION 'expected pending_review, got %', created->>'state';
    END IF;

    -- Replay returns exact same receipt
    IF classifieds.save_listing(
        seller_sub,
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1',
        NULL,
        NULL,
        jsonb_build_object(
            'categoryId', cat_id,
            'cityId', city_id,
            'title', 'هاتف مستعمل بحالة ممتازة',
            'description', 'استخدام خفيف مع العلبة',
            'priceMinor', 50000,
            'currency', 'YER',
            'condition', 'used',
            'contactPhone', '+967771234567',
            'allowPhone', true,
            'allowSms', false,
            'allowWhatsapp', true,
            'submit', true
        )
    ) <> created THEN
        RAISE EXCEPTION 'idempotent replay mismatch';
    END IF;

    -- Pending listing is not visible publicly
    IF classifieds.public_listing_detail(listing_id) <> '404'::jsonb THEN
        RAISE EXCEPTION 'pending listing leaked publicly';
    END IF;

    -- Operator approves listing
    decided := classifieds.operator_decide_listing(
        op_sub,
        'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1',
        listing_id,
        rev,
        jsonb_build_object('decision', 'approve', 'note', 'ok')
    );
    rev := (decided->>'revision')::bigint;
    IF decided->>'state' <> 'published' THEN
        RAISE EXCEPTION 'expected published, got %', decided->>'state';
    END IF;

    IF classifieds.transition_listing(seller_sub, gen_random_uuid(), listing_id, rev, NULL) IS DISTINCT FROM '400'::jsonb OR
       classifieds.transition_listing(seller_sub, gen_random_uuid(), listing_id, rev, 'submit') IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'Invalid or already approved listing was submitted';
    END IF;

    -- Public detail MUST NOT expose contactPhone
    pub := classifieds.public_listing_detail(listing_id);
    IF pub ? 'contactPhone' THEN
        RAISE EXCEPTION 'contactPhone leaked in public detail';
    END IF;
    IF pub->>'cityName' = '' THEN
        RAISE EXCEPTION 'cityName missing';
    END IF;

    -- Contact reveal succeeds for opted-in method and fails for disabled method
    contact := classifieds.reveal_listing_contact(buyer_sub, listing_id, 'whatsapp');
    IF contact->>'phone' <> '+967771234567' THEN
        RAISE EXCEPTION 'expected revealed whatsapp phone';
    END IF;
    IF classifieds.reveal_listing_contact(buyer_sub, listing_id, 'sms') <> '404'::jsonb THEN
        RAISE EXCEPTION 'disabled sms method must return 404';
    END IF;

    -- Material edit while published keeps last approved revision live publicly
    updated := classifieds.save_listing(
        seller_sub,
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2',
        listing_id,
        rev,
        jsonb_build_object(
            'categoryId', cat_id,
            'cityId', city_id,
            'title', 'عنوان جديد قيد المراجعة',
            'description', 'تعديل جديد',
            'priceMinor', 45000,
            'currency', 'YER',
            'condition', 'used',
            'contactPhone', '+967771234567',
            'allowPhone', true,
            'allowSms', false,
            'allowWhatsapp', true,
            'submit', true
        )
    );
    rev := (updated->>'revision')::bigint;
    pub := classifieds.public_listing_detail(listing_id);
    IF pub->>'title' <> 'هاتف مستعمل بحالة ممتازة' THEN
        RAISE EXCEPTION 'approved revision replaced before moderation: %', pub->>'title';
    END IF;

    -- Buyer reports listing; self-report and duplicate open report return 409
    IF classifieds.create_report(seller_sub, 'cccccccc-cccc-4ccc-8ccc-ccccccccccc0', listing_id, jsonb_build_object('reason', 'spam', 'details', '')) <> '409'::jsonb THEN
        RAISE EXCEPTION 'self-report should return 409';
    END IF;
    rep := classifieds.create_report(buyer_sub, 'cccccccc-cccc-4ccc-8ccc-ccccccccccc1', listing_id, jsonb_build_object('reason', 'spam', 'details', 'test'));
    rep_id := (rep->>'id')::bigint;
    IF classifieds.create_report(buyer_sub, 'cccccccc-cccc-4ccc-8ccc-ccccccccccc2', listing_id, jsonb_build_object('reason', 'spam', 'details', 'dup')) <> '409'::jsonb THEN
        RAISE EXCEPTION 'duplicate open report should return 409';
    END IF;

    -- Operator resolves report by suspending listing
    PERFORM classifieds.operator_resolve_report(op_sub, 'dddddddd-dddd-4ddd-8ddd-ddddddddddd1', rep_id, jsonb_build_object('resolution', 'suspend_listing', 'note', 'hidden'));
    IF classifieds.public_listing_detail(listing_id) <> '404'::jsonb THEN
        RAISE EXCEPTION 'suspended listing still visible';
    END IF;

    -- Public listing page returns valid envelope
    page := classifieds.public_listing_page(NULL, NULL, NULL, NULL, NULL, NULL, 0);
    IF jsonb_typeof(page->'items') <> 'array' THEN
        RAISE EXCEPTION 'invalid public listing page envelope';
    END IF;

    -- Operator moderation and reports queues return valid envelopes
    IF jsonb_typeof(classifieds.operator_listing_page(NULL, 0)->'items') <> 'array' THEN
        RAISE EXCEPTION 'invalid operator listing page envelope';
    END IF;
    IF jsonb_typeof(classifieds.operator_report_page(NULL, 0)->'items') <> 'array' THEN
        RAISE EXCEPTION 'invalid operator report page envelope';
    END IF;

    RAISE NOTICE 'classifieds_verify.sql: PASS';
END;
$$;
ROLLBACK;
