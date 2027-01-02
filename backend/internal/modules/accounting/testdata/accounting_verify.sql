BEGIN;

INSERT INTO identity.people(id) VALUES (900000000301), (900000000302);
INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
    ('66666666-6666-4666-8666-666666666601', 900000000301),
    ('77777777-7777-4777-8777-777777777702', 900000000302);

SET ROLE scope_runtime;

DO $$
DECLARE
    merchant_a uuid := '66666666-6666-4666-8666-666666666601';
    merchant_b uuid := '77777777-7777-4777-8777-777777777702';
    op_sub uuid := '88888888-8888-4888-8888-888888888803';
    box_a jsonb;
    sale_a jsonb;
    sale_id bigint;
    xfer_a jsonb;
    rev_a jsonb;
    sum_a jsonb;
    sum_b jsonb;
    comp_sum jsonb;
    emp_id bigint;
    wage_sum jsonb;
BEGIN
    -- 1. Merchant A creates cashbox with unknown opening balance (disclosed!)
    box_a := accounting.merchant_create_cashbox(
        merchant_a, 'YER', 'f1000000-0000-4000-8000-000000000001',
        jsonb_build_object('name', 'صندوق المحل', 'kind', 'cash', 'currency', 'YER', 'openingBalanceMinor', 0, 'openingBalanceKnown', false)
    );

    -- 2. Merchant A posts sale invoice (10,000) & transfer (50,000 — must NOT count as revenue)
    sale_a := accounting.merchant_post_entry(
        merchant_a, 'YER', 'f1000000-0000-4000-8000-000000000002',
        jsonb_build_object(
            'entryKind', 'sale_invoice', 'direction', 'debit',
            'cashboxId', (box_a->>'id')::bigint,
            'entryDate', '2026-12-15', 'amountMinor', 10000, 'currency', 'YER',
            'description', 'مبيعات نقدية'
        )
    );
    sale_id := (sale_a->>'id')::bigint;

    -- Idempotent replay returns exact same response
    IF accounting.merchant_post_entry(
        merchant_a, 'YER', 'f1000000-0000-4000-8000-000000000002',
        jsonb_build_object(
            'entryKind', 'sale_invoice', 'direction', 'debit',
            'cashboxId', (box_a->>'id')::bigint,
            'entryDate', '2026-12-15', 'amountMinor', 10000, 'currency', 'YER',
            'description', 'مبيعات نقدية'
        )
    ) <> sale_a THEN
        RAISE EXCEPTION 'post_entry replay mismatch';
    END IF;

    -- Replay with different amount returns 409
    IF accounting.merchant_post_entry(
        merchant_a, 'YER', 'f1000000-0000-4000-8000-000000000002',
        jsonb_build_object(
            'entryKind', 'sale_invoice', 'direction', 'debit',
            'cashboxId', (box_a->>'id')::bigint,
            'entryDate', '2026-12-15', 'amountMinor', 99999, 'currency', 'YER',
            'description', 'مبيعات نقدية'
        )
    ) <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on mismatched replay';
    END IF;

    xfer_a := accounting.merchant_post_entry(
        merchant_a, 'YER', 'f1000000-0000-4000-8000-000000000003',
        jsonb_build_object(
            'entryKind', 'transfer', 'direction', 'debit',
            'cashboxId', (box_a->>'id')::bigint,
            'entryDate', '2026-12-16', 'amountMinor', 50000, 'currency', 'YER',
            'description', 'تحويل بين الصناديق'
        )
    );

    sum_a := accounting.merchant_book_summary(merchant_a, 'YER', '2026-12');
    IF (sum_a->>'missingOpeningBalances')::integer <> 1 THEN
        RAISE EXCEPTION 'expected missingOpeningBalances=1, got %', sum_a;
    END IF;
    IF ((sum_a->'totalsByCurrency'->0)->>'salesMinor')::bigint <> 10000 THEN
        RAISE EXCEPTION 'transfer must not be counted as sales, got %', sum_a;
    END IF;

    -- 3. Privacy isolation: Merchant B cannot see Merchant A's entries or reverse them
    sum_b := accounting.merchant_book_summary(merchant_b, 'YER', '2026-12');
    IF jsonb_array_length(sum_b->'totalsByCurrency') <> 0 THEN
        RAISE EXCEPTION 'merchant B must not see merchant A book, got %', sum_b;
    END IF;
    IF accounting.merchant_reverse_entry(merchant_b, 'YER', 'f1000000-0000-4000-8000-000000000004', sale_id, 'محاولة وصول') <> '404'::jsonb THEN
        RAISE EXCEPTION 'merchant B must not reverse merchant A entry';
    END IF;

    -- 4. Privacy isolation: Company book cannot see Merchant A's private sale/transfer entries
    IF accounting.company_reverse_entry(op_sub, 'YER', 'f1000000-0000-4000-8000-000000000099', sale_id, 'محاولة وصول') <> '404'::jsonb THEN
        RAISE EXCEPTION 'company book must not access or reverse merchant private entry';
    END IF;
    comp_sum := accounting.company_book_summary('YER', '2026-12');
    IF coalesce((comp_sum->'totalsByCurrency'->0->>'salesMinor')::bigint, 0) <> 0 THEN
        RAISE EXCEPTION 'company book leaked merchant private sales, got %', comp_sum;
    END IF;

    -- 5. Linked reversal works once and rejects double-reversal with 409
    rev_a := accounting.merchant_reverse_entry(merchant_a, 'YER', 'f1000000-0000-4000-8000-000000000005', sale_id, 'خطأ إدخال');
    IF rev_a->>'entryKind' <> 'reversal' OR (rev_a->>'reversesEntryId')::bigint <> sale_id THEN
        RAISE EXCEPTION 'unexpected reversal %', rev_a;
    END IF;
    IF accounting.merchant_reverse_entry(merchant_a, 'YER', 'f1000000-0000-4000-8000-000000000006', sale_id, 'مكرر') <> '409'::jsonb THEN
        RAISE EXCEPTION 'expected 409 on double reversal';
    END IF;

    -- 6. Wage link to workforce (#110) in company book (isolated period 2027-01 so demo data never collides)
    SELECT (item->>'id')::bigint INTO emp_id
    FROM jsonb_array_elements(workforce.company_employee_page(NULL, NULL, 0)->'items') item
    LIMIT 1;
    IF emp_id IS NOT NULL THEN
        PERFORM accounting.company_post_entry(
            op_sub, 'YER', 'f1000000-0000-4000-8000-000000000007',
            jsonb_build_object(
                'entryKind', 'wage_accrual', 'direction', 'credit',
                'employeeId', emp_id, 'entryDate', '2027-01-20',
                'amountMinor', 120000, 'currency', 'YER', 'description', 'أجر يناير المستحق'
            )
        );
        PERFORM accounting.company_post_entry(
            op_sub, 'YER', 'f1000000-0000-4000-8000-000000000008',
            jsonb_build_object(
                'entryKind', 'advance', 'direction', 'debit',
                'employeeId', emp_id, 'entryDate', '2027-01-21',
                'amountMinor', 30000, 'currency', 'YER', 'description', 'سلفة يناير'
            )
        );
        wage_sum := accounting.company_employee_wage_summary('YER', emp_id, '2027-01');
        IF ((wage_sum->'byCurrency'->0)->>'accruedMinor')::bigint <> 120000
           OR ((wage_sum->'byCurrency'->0)->>'advancesMinor')::bigint <> 30000 THEN
            RAISE EXCEPTION 'unexpected wage summary %', wage_sum;
        END IF;
    END IF;
END;
$$;


-- =========================================================================
-- Vertical Slice 2: Allocations, re-allocation, reversal guard & receipt links
-- =========================================================================
DO $$
DECLARE
    v_actor uuid := gen_random_uuid();
    supplier_id bigint;
    other_supplier_id bigint;
    wrong_pay_id bigint;
    inv1_id bigint;
    inv2_id bigint;
    pay_id bigint;
    alloc1 jsonb;
    alloc1_id bigint;
    alloc2 jsonb;
    alloc_over jsonb;
    rev_blocked jsonb;
    rel jsonb;
    link1 jsonb;
    link_dup jsonb;
BEGIN
    supplier_id := (accounting.company_create_party(v_actor, 'YER', gen_random_uuid(),
        jsonb_build_object('kind','supplier','name','Synthetic supplier A'))->>'id')::bigint;
    other_supplier_id := (accounting.company_create_party(v_actor, 'YER', gen_random_uuid(),
        jsonb_build_object('kind','supplier','name','Synthetic supplier B'))->>'id')::bigint;
    inv1_id := (accounting.company_post_entry(v_actor, 'YER', gen_random_uuid(), jsonb_build_object(
        'entryKind', 'supplier_bill', 'direction', 'credit', 'partyId', supplier_id, 'entryDate', '2027-02-01', 'amountMinor', 10000, 'currency', 'YER', 'description', 'Bill 1'
    ))->>'id')::bigint;

    inv2_id := (accounting.company_post_entry(v_actor, 'YER', gen_random_uuid(), jsonb_build_object(
        'entryKind', 'supplier_bill', 'direction', 'credit', 'partyId', supplier_id, 'entryDate', '2027-02-02', 'amountMinor', 8000, 'currency', 'YER', 'description', 'Bill 2'
    ))->>'id')::bigint;

    pay_id := (accounting.company_post_entry(v_actor, 'YER', gen_random_uuid(), jsonb_build_object(
        'entryKind', 'payment', 'direction', 'credit', 'partyId', supplier_id, 'entryDate', '2027-02-03', 'amountMinor', 12000, 'currency', 'YER', 'description', 'Combined payment'
    ))->>'id')::bigint;

    wrong_pay_id := (accounting.company_post_entry(v_actor, 'YER', gen_random_uuid(), jsonb_build_object(
        'entryKind','payment','direction','credit','partyId',other_supplier_id,'entryDate','2027-02-03',
        'amountMinor',12000,'currency','YER')) ->> 'id')::bigint;
    IF accounting.company_allocate_entry(v_actor,'YER',gen_random_uuid(),jsonb_build_object(
        'invoiceEntryId',inv1_id,'paymentEntryId',wrong_pay_id,'amountMinor',1000)) IS DISTINCT FROM '400'::jsonb THEN
        RAISE EXCEPTION 'Allocation accepted a different supplier';
    END IF;

    -- Partial allocation 1: 7000 of 12000 to Bill 1
    alloc1 := accounting.company_allocate_entry(v_actor, 'YER', gen_random_uuid(), jsonb_build_object(
        'invoiceEntryId', inv1_id, 'paymentEntryId', pay_id, 'amountMinor', 7000, 'note', 'partial 1'
    ));
    IF (alloc1->>'amountMinor')::bigint <> 7000 THEN
        RAISE EXCEPTION 'Expected alloc1 amount 7000, got %', alloc1;
    END IF;
    alloc1_id := (alloc1->>'id')::bigint;

    -- Over-allocation: 6000 more on payment (7000 + 6000 = 13000 > 12000) -> 409
    alloc_over := accounting.company_allocate_entry(v_actor, 'YER', gen_random_uuid(), jsonb_build_object(
        'invoiceEntryId', inv2_id, 'paymentEntryId', pay_id, 'amountMinor', 6000
    ));
    IF alloc_over <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 on over-allocation, got %', alloc_over;
    END IF;

    -- Reversing Bill 1 while active allocation exists -> 409
    rev_blocked := accounting.company_reverse_entry(v_actor, 'YER', gen_random_uuid(), inv1_id, 'try reverse');
    IF rev_blocked <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 reversing allocated invoice, got %', rev_blocked;
    END IF;

    -- Release allocation 1 (allows re-allocation without a second cash movement)
    rel := accounting.company_release_allocation(v_actor, 'YER', gen_random_uuid(), alloc1_id, 'realloc');
    IF rel->>'releasedAt' IS NULL THEN
        RAISE EXCEPTION 'Expected releasedAt to be set, got %', rel;
    END IF;

    -- Re-allocate 8000 from same payment to Bill 2
    alloc2 := accounting.company_allocate_entry(v_actor, 'YER', gen_random_uuid(), jsonb_build_object(
        'invoiceEntryId', inv2_id, 'paymentEntryId', pay_id, 'amountMinor', 8000, 'note', 'reallocated'
    ));
    IF (alloc2->>'amountMinor')::bigint <> 8000 THEN
        RAISE EXCEPTION 'Expected realloc 8000, got %', alloc2;
    END IF;

    -- Now Bill 1 has zero active allocations -> reversal succeeds!
    IF accounting.company_reverse_entry(v_actor, 'YER', gen_random_uuid(), inv1_id, 'after release')->>'entryKind' <> 'reversal' THEN
        RAISE EXCEPTION 'Expected Bill 1 reversal to succeed after release';
    END IF;

    -- Optional supplier bill <-> inventory receipt link (partial receipt ref)
    link1 := accounting.company_link_receipt(v_actor, 'YER', gen_random_uuid(), inv2_id, jsonb_build_object(
        'inventoryReceiptRef', 'GRN-VERIFY-001', 'receivedNote', 'partial batch', 'linkedAmountMinor', 4000
    ));
    IF link1->>'inventoryReceiptRef' <> 'GRN-VERIFY-001' THEN
        RAISE EXCEPTION 'Expected receipt link GRN-VERIFY-001, got %', link1;
    END IF;

    -- Duplicate receipt link on same bill -> 409
    link_dup := accounting.company_link_receipt(v_actor, 'YER', gen_random_uuid(), inv2_id, jsonb_build_object(
        'inventoryReceiptRef', 'GRN-VERIFY-001'
    ));
    IF link_dup <> '409'::jsonb THEN
        RAISE EXCEPTION 'Expected 409 on duplicate receipt link, got %', link_dup;
    END IF;
END;
$$;

ROLLBACK;
