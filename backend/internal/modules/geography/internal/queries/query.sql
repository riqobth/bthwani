-- name: ListOperatorServiceAreas :many
SELECT city_id, country_code, city_name, city_active, city_revision,
       service_area_id, service_area_name, service_area_active, service_area_revision
FROM geography.operator_service_areas
ORDER BY country_code, city_name COLLATE "C", city_id, service_area_name COLLATE "C", service_area_id;

-- name: ListActiveServiceAreas :many
SELECT city_id, country_code, city_name, service_area_id, service_area_name
FROM geography.active_service_areas
ORDER BY country_code, city_name COLLATE "C", city_id, service_area_name COLLATE "C", service_area_id;

-- name: CreateCity :one
SELECT geography.create_city(sqlc.arg(operator_subject)::uuid, sqlc.arg(country_code)::text,
    sqlc.arg(name)::text)::bigint AS id;

-- name: UpdateCity :one
SELECT geography.update_city(sqlc.arg(operator_subject)::uuid, sqlc.arg(city_id)::bigint,
    sqlc.arg(expected_revision)::bigint, sqlc.arg(country_code)::text,
    sqlc.arg(name)::text, sqlc.arg(active)::boolean)::bigint AS revision;

-- name: CreateServiceArea :one
SELECT geography.create_service_area(sqlc.arg(operator_subject)::uuid,
    sqlc.arg(city_id)::bigint, sqlc.arg(name)::text)::bigint AS id;

-- name: UpdateServiceArea :one
SELECT geography.update_service_area(sqlc.arg(operator_subject)::uuid,
    sqlc.arg(service_area_id)::bigint, sqlc.arg(expected_revision)::bigint,
    sqlc.arg(name)::text, sqlc.arg(active)::boolean)::bigint AS revision;

-- name: ReadOperatorCity :one
SELECT city_id, country_code, city_name, city_active, city_revision
FROM geography.operator_service_areas WHERE city_id=sqlc.arg(city_id)::bigint LIMIT 1;

-- name: ReadOperatorServiceArea :one
SELECT service_area_id, city_id, service_area_name, service_area_active, service_area_revision
FROM geography.operator_service_areas WHERE service_area_id=sqlc.arg(service_area_id)::bigint;
