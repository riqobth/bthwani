-- Idempotent synthetic accounting demo data (local development only).
DO $$
DECLARE
    op_sub uuid := '00000000-0000-4000-8000-000000000099';
    box_res jsonb;
    box_id bigint;
    party_res jsonb;
    emp_id bigint;
    b_id bigint;
BEGIN
    b_id := accounting.ensure_company_book('YER');

    -- Cashbox
    SELECT id INTO box_id FROM accounting.cashboxes WHERE book_id = b_id AND name = 'الصندوق الرئيسي للشركة' AND currency = 'YER' LIMIT 1;
    IF box_id IS NULL THEN
        box_res := accounting.company_create_cashbox(
            op_sub, 'YER', 'a1000000-0000-4000-8000-000000000001',
            jsonb_build_object('name', 'الصندوق الرئيسي للشركة', 'kind', 'cash', 'currency', 'YER', 'openingBalanceMinor', 500000, 'openingBalanceKnown', true)
        );
        box_id := (box_res->>'id')::bigint;
    END IF;

    -- Supplier party
    IF NOT EXISTS (SELECT 1 FROM accounting.parties WHERE book_id = b_id AND name = 'مورد التغليف الحديث') THEN
        party_res := accounting.company_create_party(
            op_sub, 'YER', 'a1000000-0000-4000-8000-000000000002',
            jsonb_build_object('kind', 'supplier', 'name', 'مورد التغليف الحديث', 'phone', '+967773004400', 'notes', 'بيانات تطوير محلية')
        );
        PERFORM accounting.company_post_entry(
            op_sub, 'YER', 'a1000000-0000-4000-8000-000000000003',
            jsonb_build_object(
                'entryKind', 'supplier_bill', 'direction', 'credit',
                'partyId', (party_res->>'id')::bigint,
                'entryDate', to_char(CURRENT_DATE, 'YYYY-MM-DD'),
                'amountMinor', 75000, 'currency', 'YER',
                'description', 'فاتورة مواد تغليف تجريبية',
                'referenceCode', 'BILL-DEMO-01'
            )
        );
    END IF;

    -- Wage accrual & advance linked to first company employee (#110)
    SELECT id INTO emp_id FROM workforce.employees WHERE scope = 'company' ORDER BY id LIMIT 1;
    IF emp_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM accounting.entries WHERE book_id = b_id AND employee_id = emp_id AND reference_code = 'WAGE-DEMO-01'
    ) THEN
        PERFORM accounting.company_post_entry(
            op_sub, 'YER', 'a1000000-0000-4000-8000-000000000004',
            jsonb_build_object(
                'entryKind', 'wage_accrual', 'direction', 'credit',
                'employeeId', emp_id,
                'entryDate', to_char(CURRENT_DATE, 'YYYY-MM-DD'),
                'amountMinor', 150000, 'currency', 'YER',
                'description', 'استحقاق أجر الفترة التجريبي',
                'referenceCode', 'WAGE-DEMO-01'
            )
        );
        PERFORM accounting.company_post_entry(
            op_sub, 'YER', 'a1000000-0000-4000-8000-000000000005',
            jsonb_build_object(
                'entryKind', 'advance', 'direction', 'debit',
                'employeeId', emp_id,
                'cashboxId', box_id,
                'entryDate', to_char(CURRENT_DATE, 'YYYY-MM-DD'),
                'amountMinor', 30000, 'currency', 'YER',
                'description', 'سلفة تجريبية',
                'referenceCode', 'ADV-DEMO-01'
            )
        );
    END IF;
END;
$$;
