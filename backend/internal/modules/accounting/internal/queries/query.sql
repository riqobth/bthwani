-- name: MerchantBookSummary :one
SELECT accounting.merchant_book_summary(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.narg('target_period')::text
);

-- name: MerchantEntriesPage :one
SELECT accounting.merchant_entries_page(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.narg('target_period')::text,
    sqlc.narg('filter_kind')::text,
    sqlc.arg('after_offset')::integer
);

-- name: MerchantCreateParty :one
SELECT accounting.merchant_create_party(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('body')::jsonb
);

-- name: MerchantCreateCashbox :one
SELECT accounting.merchant_create_cashbox(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('body')::jsonb
);

-- name: MerchantPostEntry :one
SELECT accounting.merchant_post_entry(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('body')::jsonb
);

-- name: MerchantReverseEntry :one
SELECT accounting.merchant_reverse_entry(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_entry')::bigint,
    sqlc.arg('reason_text')::text
);

-- name: CompanyBookSummary :one
SELECT accounting.company_book_summary(
    sqlc.arg('currency_code')::text,
    sqlc.narg('target_period')::text
);

-- name: CompanyEntriesPage :one
SELECT accounting.company_entries_page(
    sqlc.arg('currency_code')::text,
    sqlc.narg('target_period')::text,
    sqlc.narg('filter_kind')::text,
    sqlc.arg('after_offset')::integer
);

-- name: CompanyCreateParty :one
SELECT accounting.company_create_party(
    sqlc.arg('actor')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('body')::jsonb
);

-- name: CompanyCreateCashbox :one
SELECT accounting.company_create_cashbox(
    sqlc.arg('actor')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('body')::jsonb
);

-- name: CompanyPostEntry :one
SELECT accounting.company_post_entry(
    sqlc.arg('actor')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('body')::jsonb
);

-- name: CompanyReverseEntry :one
SELECT accounting.company_reverse_entry(
    sqlc.arg('actor')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_entry')::bigint,
    sqlc.arg('reason_text')::text
);

-- name: CompanyEmployeeWageSummary :one
SELECT accounting.company_employee_wage_summary(
    sqlc.arg('currency_code')::text,
    sqlc.arg('target_emp')::bigint,
    sqlc.narg('target_period')::text
);

-- name: MerchantAllocateEntry :one
SELECT accounting.merchant_allocate_entry(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('body')::jsonb
);

-- name: MerchantReleaseAllocation :one
SELECT accounting.merchant_release_allocation(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_alloc')::bigint,
    sqlc.arg('reason_text')::text
);

-- name: MerchantListAllocations :one
SELECT accounting.merchant_list_allocations(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.narg('filter_entry')::bigint
);

-- name: MerchantLinkReceipt :one
SELECT accounting.merchant_link_receipt(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_entry')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: MerchantListReceiptLinks :one
SELECT accounting.merchant_list_receipt_links(
    sqlc.arg('subject')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('target_entry')::bigint
);

-- name: CompanyAllocateEntry :one
SELECT accounting.company_allocate_entry(
    sqlc.arg('actor')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('body')::jsonb
);

-- name: CompanyReleaseAllocation :one
SELECT accounting.company_release_allocation(
    sqlc.arg('actor')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_alloc')::bigint,
    sqlc.arg('reason_text')::text
);

-- name: CompanyListAllocations :one
SELECT accounting.company_list_allocations(
    sqlc.arg('currency_code')::text,
    sqlc.narg('filter_entry')::bigint
);

-- name: CompanyLinkReceipt :one
SELECT accounting.company_link_receipt(
    sqlc.arg('actor')::uuid,
    sqlc.arg('currency_code')::text,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_entry')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: CompanyListReceiptLinks :one
SELECT accounting.company_list_receipt_links(
    sqlc.arg('currency_code')::text,
    sqlc.arg('target_entry')::bigint
);

-- name: HasOperatorPermission :one
SELECT operators.has_permission(
    sqlc.arg('subject')::uuid,
    sqlc.arg('perm_key')::text
)::boolean AS allowed;
