-- name: IsActiveOperator :one
SELECT EXISTS(
    SELECT 1 FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = $1 AND o.state = 'active'
)::boolean AS active;

-- name: AuthorizePlatformObservability :one
SELECT identity.authorize_platform_observability(sqlc.arg(subject)::uuid)::boolean;

-- name: ListOperatorMerchants :many
SELECT id, person_id, state FROM operators.merchant_accounts ORDER BY id;

-- name: GetOperatorMerchant :one
SELECT id, person_id, state FROM operators.merchant_accounts WHERE person_id = $1;

-- name: SetMerchantState :one
SELECT operators.set_merchant_state(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_person)::bigint,
 sqlc.arg(new_state)::text)::bigint AS merchant_id;

-- name: ListOperatorCaptains :many
SELECT person_id, active, service, requested_service FROM operators.captain_accounts ORDER BY person_id;

-- name: GetOperatorCaptain :one
SELECT person_id, active, service, requested_service FROM operators.captain_accounts WHERE person_id = $1;

-- name: SetCaptainState :one
SELECT operators.set_captain_service_state(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_person)::bigint,
 sqlc.arg(is_active)::boolean, sqlc.narg(service)::text, sqlc.arg(reject_request)::boolean)::bigint AS person_id;

-- name: GetAccountProfile :one
SELECT person_id, merchant_state, captain_state, is_operator
FROM identity.account_profiles
WHERE provider_subject = $1;

-- name: RegisterPerson :one
SELECT identity.register_person(sqlc.arg(subject)::uuid)::bigint AS person_id;

-- name: ApplyMerchant :one
SELECT identity.apply_merchant(sqlc.arg(subject)::uuid)::bigint AS merchant_id;

-- name: ApplyCaptain :one
SELECT identity.apply_captain(sqlc.arg(subject)::uuid)::bigint AS person_id;

-- name: StaffRead :one
SELECT identity.staff_read(sqlc.arg(subject)::uuid,sqlc.arg(operation)::text,sqlc.narg(target_store)::bigint)::jsonb AS result;

-- name: StaffRequest :one
SELECT identity.staff_request(sqlc.arg(subject)::uuid,sqlc.arg(operation)::text,sqlc.narg(target_store)::bigint,
 sqlc.narg(invitation)::uuid,sqlc.arg(body)::jsonb)::jsonb AS result;

-- name: GetLinkedPersonID :one
SELECT person_id FROM identity.identity_links WHERE provider_subject = sqlc.arg(provider_subject)::uuid;

-- name: GrantSupportTemporaryAccess :one
SELECT identity.grant_support_temporary_access(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_key)::uuid,
    sqlc.arg(target_support_person)::bigint,
    sqlc.arg(target_person)::bigint,
    sqlc.arg(target_scope_kind)::text,
    sqlc.arg(target_scope_id)::bigint,
    sqlc.arg(ttl_seconds)::integer,
    sqlc.arg(grant_reason)::text
)::jsonb AS result;

-- name: RevokeSupportTemporaryAccess :one
SELECT identity.revoke_support_temporary_access(
    sqlc.arg(subject)::uuid,
    sqlc.arg(grant_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(request_key)::uuid,
    sqlc.arg(revoke_reason)::text
)::jsonb AS result;

-- name: VerifySupportTemporaryAccess :one
SELECT identity.verify_support_temporary_access(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_scope_kind)::text,
    sqlc.arg(target_scope_id)::bigint
)::jsonb AS result;

-- name: ListSupportTemporaryAccess :one
SELECT identity.list_support_temporary_access(sqlc.arg(subject)::uuid)::jsonb AS result;
-- name: StoreSupportCases :one
SELECT identity.store_support_cases(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint, sqlc.narg(before_request)::bigint, sqlc.narg(before_grant)::bigint)::jsonb AS result;

-- name: GrantStoreSupport :one
SELECT identity.grant_store_support_access(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_case)::bigint, sqlc.arg(support_person)::bigint, sqlc.arg(request_key)::uuid,
 sqlc.arg(ttl_seconds)::integer, sqlc.arg(reason)::text)::jsonb AS result;

-- name: RevokeStoreSupport :one
SELECT identity.revoke_store_support_access(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(grant_id)::bigint, sqlc.arg(expected)::bigint, sqlc.arg(request_key)::uuid,
 sqlc.arg(reason)::text)::jsonb AS result;

-- name: ReadStoreSupport :one
SELECT identity.read_store_support_access(sqlc.arg(subject)::uuid, sqlc.arg(target_case)::bigint)::jsonb AS result;
-- name: RequestStoreSupport :one
SELECT identity.request_store_support_access(sqlc.arg(subject)::uuid,sqlc.arg(target_case)::bigint);

-- name: StoreSupportHistory :one
SELECT identity.store_support_read_history(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(grant_id)::bigint,sqlc.narg(before_id)::bigint);
