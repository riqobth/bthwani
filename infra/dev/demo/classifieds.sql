-- Idempotent synthetic classifieds demo data (local development only).
-- Creates 2 published personal listings and 1 pending_review listing for Operator moderation.
DO $$
DECLARE
    demo_sub uuid := '99999999-9999-4999-8999-999999999107';
    demo_person bigint := 900000009107;
    op_sub uuid := '99999999-9999-4999-8999-999999999108';
    cat_id bigint;
    city_id bigint;
    res jsonb;
    lid bigint;
    rev bigint;
BEGIN
    INSERT INTO identity.people(id) VALUES (demo_person) ON CONFLICT (id) DO NOTHING;
    INSERT INTO identity.identity_links(provider_subject, person_id)
    VALUES (demo_sub, demo_person)
    ON CONFLICT (provider_subject) DO NOTHING;

    SELECT id INTO cat_id FROM catalog.product_categories WHERE active ORDER BY id LIMIT 1;
    SELECT id INTO city_id FROM geography.cities WHERE active ORDER BY id LIMIT 1;
    IF cat_id IS NULL OR city_id IS NULL THEN
        RAISE NOTICE 'classifieds demo skipped: missing active category or city';
        RETURN;
    END IF;

    -- 1) Published listing with phone + whatsapp
    res := classifieds.save_listing(
        demo_sub,
        '99999999-9999-4999-8999-000000000001',
        NULL,
        NULL,
        jsonb_build_object(
            'categoryId', cat_id,
            'cityId', city_id,
            'title', 'هاتف ذكي مستعمل بحالة ممتازة',
            'description', 'استخدام شهرين فقط مع الشاحن الأصلي والعلبة. التسليم باليد داخل المدينة.',
            'priceMinor', 45000,
            'currency', 'YER',
            'condition', 'used',
            'contactPhone', '+967770001107',
            'allowPhone', true,
            'allowSms', false,
            'allowWhatsapp', true,
            'submit', true
        )
    );
    lid := (res->>'id')::bigint;
    rev := (res->>'revision')::bigint;
    IF res->>'state' = 'pending_review' THEN
        PERFORM classifieds.operator_decide_listing(
            op_sub,
            '99999999-9999-4999-8999-000000000101',
            lid,
            rev,
            jsonb_build_object('decision', 'approve', 'note', 'معتمد للتجربة المحلية')
        );
    END IF;

    -- 2) Published listing with SMS + phone
    res := classifieds.save_listing(
        demo_sub,
        '99999999-9999-4999-8999-000000000002',
        NULL,
        NULL,
        jsonb_build_object(
            'categoryId', cat_id,
            'cityId', city_id,
            'title', 'دراجة هوائية رياضية شبه جديدة',
            'description', 'مناسبة للمشوار اليومي والرياضة. المعاينة متاحة مساءً.',
            'priceMinor', 28000,
            'currency', 'YER',
            'condition', 'used',
            'contactPhone', '+967770001108',
            'allowPhone', true,
            'allowSms', true,
            'allowWhatsapp', false,
            'submit', true
        )
    );
    lid := (res->>'id')::bigint;
    rev := (res->>'revision')::bigint;
    IF res->>'state' = 'pending_review' THEN
        PERFORM classifieds.operator_decide_listing(
            op_sub,
            '99999999-9999-4999-8999-000000000102',
            lid,
            rev,
            jsonb_build_object('decision', 'approve', 'note', 'معتمد للتجربة المحلية')
        );
    END IF;

    -- 3) Pending listing for Operator moderation queue demo
    PERFORM classifieds.save_listing(
        demo_sub,
        '99999999-9999-4999-8999-000000000003',
        NULL,
        NULL,
        jsonb_build_object(
            'categoryId', cat_id,
            'cityId', city_id,
            'title', 'طاولة مكتب خشبية قيد المراجعة',
            'description', 'إعلان تجريبي بانتظار اعتماد المشغل.',
            'priceMinor', 15000,
            'currency', 'YER',
            'condition', 'new',
            'contactPhone', '+967770001109',
            'allowPhone', true,
            'allowSms', false,
            'allowWhatsapp', true,
            'submit', true
        )
    );
END;
$$;
