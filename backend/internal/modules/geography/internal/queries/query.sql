-- name: ListOperatorServiceAreas :many
SELECT city_id, country_code, city_name, city_active, city_revision,
       service_area_id, service_area_name, service_area_active, service_area_revision
FROM geography.operator_service_areas
ORDER BY country_code, city_name COLLATE "C", city_id, service_area_name COLLATE "C", service_area_id;

-- name: ListActiveServiceAreas :many
SELECT city_id, country_code, city_name, service_area_id, service_area_name
FROM geography.active_service_areas
ORDER BY country_code, city_name COLLATE "C", city_id, service_area_name COLLATE "C", service_area_id;

-- name: ListPublicCities :many
SELECT id, country_code, name
FROM geography.public_cities
ORDER BY country_code, name COLLATE "C", id;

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
SELECT city_id, country_code, city_name, schedule_enabled, open_now, weekly_hours, revision
FROM geography.public_city_operating_hours
ORDER BY country_code, city_name COLLATE "C", city_id;

-- name: ReadCityOperatingHours :one
SELECT city_id, country_code, city_name, schedule_enabled, open_now, weekly_hours, revision
FROM geography.public_city_operating_hours
WHERE city_id = sqlc.arg(city_id)::bigint;

-- name: SetCityOperatingHours :one
SELECT geography.set_city_operating_hours(
    sqlc.arg(operator_subject)::uuid, sqlc.arg(city_id)::bigint,
    sqlc.arg(schedule_enabled)::boolean, sqlc.arg(weekly_hours)::jsonb,
    sqlc.narg(expected_revision)::bigint
)::bigint AS revision;

-- name: ListServiceAreaGeofences :one
SELECT geography.list_service_area_geofences(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: SetServiceAreaGeofence :one
SELECT geography.set_service_area_geofence(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_area)::bigint,
    sqlc.arg(geometry_kind)::text,
    sqlc.narg(center_lat)::double precision,
    sqlc.narg(center_lng)::double precision,
    sqlc.narg(radius_meters)::integer,
    sqlc.narg(polygon_points)::jsonb,
    sqlc.arg(base_fee_minor)::bigint,
    sqlc.arg(currency)::text,
    sqlc.narg(expected_revision)::bigint
)::jsonb AS result;

-- name: ResolveDeliveryZone :one
SELECT geography.resolve_delivery_zone(
    sqlc.arg(latitude)::double precision,
    sqlc.arg(longitude)::double precision,
    sqlc.narg(filter_city_id)::bigint
)::jsonb AS result;

-- name: PublicDeliveryBaseFee :one
SELECT geography.public_delivery_base_fee(sqlc.arg(target)::bigint)::jsonb AS result;
