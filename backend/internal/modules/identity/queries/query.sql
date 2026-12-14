-- name: IsActiveOperator :one
SELECT EXISTS(
    SELECT 1 FROM scope_probe.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = $1 AND o.state = 'active'
)::boolean AS active;

-- name: ListOperatorMerchants :many
SELECT id, person_id, state FROM operators.merchant_accounts ORDER BY id;

-- name: GetOperatorMerchant :one
SELECT id, person_id, state FROM operators.merchant_accounts WHERE person_id = $1;

-- name: SetMerchantState :one
SELECT operators.set_merchant_state(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_person)::bigint,
 sqlc.arg(new_state)::text)::bigint AS merchant_id;

-- name: ListOperatorCaptains :many
SELECT person_id, active FROM operators.captain_accounts ORDER BY person_id;

-- name: GetOperatorCaptain :one
SELECT person_id, active FROM operators.captain_accounts WHERE person_id = $1;

-- name: SetCaptainState :one
SELECT operators.set_captain_state(sqlc.arg(operator_subject)::uuid, sqlc.arg(target_person)::bigint,
 sqlc.arg(is_active)::boolean)::bigint AS person_id;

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
