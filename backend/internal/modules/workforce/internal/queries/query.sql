-- name: CompanyEmployeePage :one
SELECT workforce.company_employee_page(
    sqlc.narg('filter_status')::text,
    sqlc.narg('query_text')::text,
    sqlc.arg('after_offset')::integer
);

-- name: CompanyEmployeeDetail :one
SELECT workforce.company_employee_detail(sqlc.arg('target_id')::bigint);

-- name: CompanySaveEmployee :one
SELECT workforce.company_save_employee(
    sqlc.arg('actor')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.narg('target_id')::bigint,
    sqlc.narg('expected_revision')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: CompanyEndEmployee :one
SELECT workforce.company_end_employee(
    sqlc.arg('actor')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_id')::bigint,
    sqlc.arg('expected_revision')::bigint,
    sqlc.arg('end_date_text')::text,
    sqlc.arg('reason_text')::text
);

-- name: CompanySaveShift :one
SELECT workforce.company_save_shift(
    sqlc.arg('actor')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_employee')::bigint,
    sqlc.narg('shift_id')::bigint,
    sqlc.narg('expected_revision')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: CompanyDeleteShift :one
SELECT workforce.company_delete_shift(
    sqlc.arg('actor')::uuid,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_employee')::bigint,
    sqlc.arg('shift_id')::bigint,
    sqlc.arg('expected_revision')::bigint
);

-- name: StoreEmployeePage :one
SELECT workforce.store_employee_page(
    sqlc.arg('subject')::uuid,
    sqlc.arg('target_store')::bigint,
    sqlc.narg('filter_status')::text,
    sqlc.narg('query_text')::text,
    sqlc.arg('after_offset')::integer
);

-- name: StoreEmployeeDetail :one
SELECT workforce.store_employee_detail(
    sqlc.arg('subject')::uuid,
    sqlc.arg('target_store')::bigint,
    sqlc.arg('target_id')::bigint
);

-- name: StoreSaveEmployee :one
SELECT workforce.store_save_employee(
    sqlc.arg('subject')::uuid,
    sqlc.arg('target_store')::bigint,
    sqlc.arg('command_id')::uuid,
    sqlc.narg('target_id')::bigint,
    sqlc.narg('expected_revision')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: StoreEndEmployee :one
SELECT workforce.store_end_employee(
    sqlc.arg('subject')::uuid,
    sqlc.arg('target_store')::bigint,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_id')::bigint,
    sqlc.arg('expected_revision')::bigint,
    sqlc.arg('end_date_text')::text,
    sqlc.arg('reason_text')::text
);

-- name: StoreSaveShift :one
SELECT workforce.store_save_shift(
    sqlc.arg('subject')::uuid,
    sqlc.arg('target_store')::bigint,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_employee')::bigint,
    sqlc.narg('shift_id')::bigint,
    sqlc.narg('expected_revision')::bigint,
    sqlc.arg('body')::jsonb
);

-- name: StoreDeleteShift :one
SELECT workforce.store_delete_shift(
    sqlc.arg('subject')::uuid,
    sqlc.arg('target_store')::bigint,
    sqlc.arg('command_id')::uuid,
    sqlc.arg('target_employee')::bigint,
    sqlc.arg('shift_id')::bigint,
    sqlc.arg('expected_revision')::bigint
);

-- name: HasOperatorPermission :one
SELECT operators.has_permission(
    sqlc.arg('subject')::uuid,
    sqlc.arg('perm_key')::text
)::boolean AS allowed;
