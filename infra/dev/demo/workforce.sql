-- Idempotent synthetic workforce demo data (local development only).
DO $$
DECLARE
    op_sub uuid := '00000000-0000-4000-8000-000000000099';
    emp_id bigint;
    v_store_id bigint;
    owner_sub uuid;
    res jsonb;
BEGIN
    -- Company employees (synthetic)
    IF NOT EXISTS (SELECT 1 FROM workforce.employees WHERE scope = 'company' AND full_name = 'أحمد سالم المنصور') THEN
        res := workforce.company_save_employee(
            op_sub,
            'e1000000-0000-4000-8000-000000000001',
            NULL,
            NULL,
            jsonb_build_object(
                'fullName', 'أحمد سالم المنصور',
                'jobTitle', 'محاسب رئيسي',
                'department', 'المالية الداخلية',
                'phone', '+967771001100',
                'employmentStatus', 'active',
                'startDate', '2026-01-10',
                'notes', 'بيانات تطوير محلية وهمية',
                'documents', jsonb_build_array(
                    jsonb_build_object('title', 'بطاقة هوية', 'kind', 'id_card', 'refCode', 'DEMO-ID-01', 'expiresAt', '2030-01-10')
                )
            )
        );
        emp_id := (res->>'id')::bigint;
        IF emp_id IS NOT NULL THEN
            PERFORM workforce.company_save_shift(
                op_sub,
                'e1000000-0000-4000-8000-000000000002',
                emp_id,
                NULL,
                NULL,
                jsonb_build_object('dayOfWeek', 0, 'startTime', '09:00', 'endTime', '17:00', 'label', 'صباحي', 'active', true)
            );
        END IF;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM workforce.employees WHERE scope = 'company' AND full_name = 'منى عبدالله يحيى') THEN
        PERFORM workforce.company_save_employee(
            op_sub,
            'e1000000-0000-4000-8000-000000000003',
            NULL,
            NULL,
            jsonb_build_object(
                'fullName', 'منى عبدالله يحيى',
                'jobTitle', 'منسقة تشغيل ودعم',
                'department', 'التشغيل',
                'phone', '+967771002200',
                'employmentStatus', 'active',
                'startDate', '2026-03-01',
                'notes', 'بيانات تطوير محلية وهمية',
                'documents', '[]'::jsonb
            )
        );
    END IF;

    -- Store employee (attached to first store with a linked owner, if any)
    SELECT s.id, l.provider_subject INTO v_store_id, owner_sub
    FROM merchants.stores s
    JOIN identity.identity_links l ON l.person_id = identity.current_staff_owner(s.id)
    ORDER BY s.id
    LIMIT 1;

    IF v_store_id IS NOT NULL AND owner_sub IS NOT NULL THEN
        IF NOT EXISTS (SELECT 1 FROM workforce.employees e WHERE e.scope = 'store' AND e.store_id = v_store_id AND e.full_name = 'خالد محمد حسن') THEN
            res := workforce.store_save_employee(
                owner_sub,
                v_store_id,
                'e1000000-0000-4000-8000-000000000004',
                NULL,
                NULL,
                jsonb_build_object(
                    'fullName', 'خالد محمد حسن',
                    'jobTitle', 'مسؤول مبيعات',
                    'department', 'المبيعات',
                    'phone', '+967772003300',
                    'employmentStatus', 'active',
                    'startDate', '2026-05-01',
                    'notes', 'بيانات تطوير محلية وهمية',
                    'documents', '[]'::jsonb
                )
            );
            emp_id := (res->>'id')::bigint;
            IF emp_id IS NOT NULL THEN
                PERFORM workforce.store_save_shift(
                    owner_sub,
                    v_store_id,
                    'e1000000-0000-4000-8000-000000000005',
                    emp_id,
                    NULL,
                    NULL,
                    jsonb_build_object('dayOfWeek', 1, 'startTime', '10:00', 'endTime', '18:00', 'label', 'نهاري', 'active', true)
                );
            END IF;
        END IF;
    END IF;
END;
$$;
