-- name: Public :one
SELECT appearance.public_value(sqlc.arg(app)::text);
-- name: State :one
SELECT appearance.app_state(sqlc.arg(subject)::uuid,sqlc.arg(app)::text);
-- name: Change :one
SELECT appearance.change_app(sqlc.arg(subject)::uuid,sqlc.arg(app)::text,sqlc.arg(revision)::bigint,
 sqlc.arg(command)::text,sqlc.narg(value)::jsonb,sqlc.narg(restore)::bigint);
-- name: Personal :one
SELECT appearance.personal_state(sqlc.arg(subject)::uuid);
-- name: ChangePersonal :one
SELECT appearance.change_personal(sqlc.arg(subject)::uuid,sqlc.arg(revision)::bigint,sqlc.narg(accent)::text);
