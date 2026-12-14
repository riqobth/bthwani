-- name: ListAccessibleStores :many
SELECT s.id, s.name FROM scope_probe.stores s
JOIN scope_probe.grants g ON g.store_id = s.id
WHERE g.person_id = $1 AND g.revoked_at IS NULL ORDER BY s.id;
-- name: GetAccessibleStore :one
SELECT s.id, s.name FROM scope_probe.stores s
JOIN scope_probe.grants g ON g.store_id = s.id
WHERE g.person_id = $1 AND s.id = $2 AND g.revoked_at IS NULL;
