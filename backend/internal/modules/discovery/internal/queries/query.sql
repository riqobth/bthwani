-- name: FavoriteState :one
SELECT discovery.favorite_state(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(desired)::boolean)::jsonb AS result;
-- name: ListFavorites :one
SELECT discovery.list_favorites(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;
