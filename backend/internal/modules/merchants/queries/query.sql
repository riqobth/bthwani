-- name: ListAccessibleStores :many
SELECT s.id, s.name FROM scope_probe.stores s
JOIN merchants.store_owners o ON o.store_id = s.id
JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
JOIN scope_probe.grants g ON g.store_id = s.id
WHERE g.person_id = $1 AND g.revoked_at IS NULL ORDER BY s.id;
-- name: GetAccessibleStore :one
SELECT s.id, s.name FROM scope_probe.stores s
JOIN merchants.store_owners o ON o.store_id = s.id
JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
JOIN scope_probe.grants g ON g.store_id = s.id
WHERE g.person_id = $1 AND s.id = $2 AND g.revoked_at IS NULL;

-- name: CreateStoreDraft :one
SELECT merchants.create_draft(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid, sqlc.arg(display_name)::text)::bigint AS store_id;
