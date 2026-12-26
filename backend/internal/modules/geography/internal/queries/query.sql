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

-- name: ListCustomerAddresses :many
SELECT id, label, service_area_id, city_id, country_code, city_name,
       service_area_name, service_area_active, address, recipient_name, is_default, revision, latitude, longitude
FROM geography.customer_saved_addresses
WHERE provider_subject = sqlc.arg(subject)::uuid
ORDER BY is_default DESC, id DESC;

-- name: GetCustomerAddress :one
SELECT id, label, service_area_id, city_id, country_code, city_name,
       service_area_name, service_area_active, address, recipient_name, is_default, revision, latitude, longitude
FROM geography.customer_saved_addresses
WHERE provider_subject = sqlc.arg(subject)::uuid AND id = sqlc.arg(id)::bigint;

-- name: CreateCustomerAddress :one
SELECT geography.create_customer_address_with_pin(
    sqlc.arg(subject)::uuid, sqlc.arg(label)::text, sqlc.arg(service_area_id)::bigint,
    sqlc.arg(address)::text, sqlc.arg(recipient_name)::text, sqlc.arg(is_default)::boolean,
 sqlc.narg(latitude)::double precision,sqlc.narg(longitude)::double precision
)::bigint AS id;

-- name: UpdateCustomerAddress :one
SELECT geography.update_customer_address_with_pin(
    sqlc.arg(subject)::uuid, sqlc.arg(id)::bigint, sqlc.arg(expected_revision)::bigint,
    sqlc.arg(label)::text, sqlc.arg(service_area_id)::bigint,
    sqlc.arg(address)::text, sqlc.arg(recipient_name)::text, sqlc.arg(is_default)::boolean,
 sqlc.arg(pin_provided)::boolean,sqlc.narg(latitude)::double precision,sqlc.narg(longitude)::double precision
)::bigint AS revision;

-- name: DeleteCustomerAddress :one
SELECT geography.delete_customer_address(
    sqlc.arg(subject)::uuid, sqlc.arg(id)::bigint, sqlc.arg(expected_revision)::bigint
)::bigint AS result;

-- name: ListCityOperatingHours :many
SELECT c.id AS city_id, c.country_code, c.name AS city_name,
       COALESCE(h.schedule_enabled, false) AS schedule_enabled,
       geography.city_platform_open(c.id, now()) AS open_now,
       COALESCE(h.weekly_hours, '[[],[],[],[],[],[],[]]'::jsonb) AS weekly_hours,
       COALESCE(h.revision, 1)::bigint AS revision
FROM geography.cities c
LEFT JOIN geography.city_operating_hours h ON h.city_id = c.id
WHERE c.active = true
ORDER BY c.country_code, c.name COLLATE "C", c.id;

-- name: ReadCityOperatingHours :one
SELECT c.id AS city_id, c.country_code, c.name AS city_name,
       COALESCE(h.schedule_enabled, false) AS schedule_enabled,
       geography.city_platform_open(c.id, now()) AS open_now,
       COALESCE(h.weekly_hours, '[[],[],[],[],[],[],[]]'::jsonb) AS weekly_hours,
       COALESCE(h.revision, 1)::bigint AS revision
FROM geography.cities c
LEFT JOIN geography.city_operating_hours h ON h.city_id = c.id
WHERE c.id = sqlc.arg(city_id)::bigint;

-- name: UpsertCityOperatingHours :one
INSERT INTO geography.city_operating_hours (city_id, schedule_enabled, weekly_hours, revision, updated_at, updated_by_subject)
VALUES (
    sqlc.arg(city_id)::bigint,
    sqlc.arg(schedule_enabled)::boolean,
    sqlc.arg(weekly_hours)::jsonb,
    1,
    now(),
    sqlc.arg(operator_subject)::uuid
)
ON CONFLICT (city_id) DO UPDATE SET
    schedule_enabled = EXCLUDED.schedule_enabled,
    weekly_hours = EXCLUDED.weekly_hours,
    revision = geography.city_operating_hours.revision + 1,
    updated_at = now(),
    updated_by_subject = EXCLUDED.updated_by_subject
WHERE sqlc.narg(expected_revision)::bigint IS NULL
   OR geography.city_operating_hours.revision = sqlc.narg(expected_revision)::bigint
RETURNING revision;
