-- name: CreateOrder :one
SELECT commerce.create_order_with_delivery_source(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid, sqlc.arg(item_ids)::bigint[], sqlc.arg(quantities)::integer[],
 sqlc.narg(handover_method)::text, sqlc.narg(service_area_id)::bigint,
 sqlc.narg(delivery_address)::text, sqlc.narg(recipient_name)::text,
 sqlc.narg(delivery_source)::text)::bigint AS order_id;

-- name: ListCustomerOrders :many
SELECT id, store_id, status, currency, total_minor, revision, delivery_status, payment_status,
       handover_method, delivery_service_area_id, delivery_city_name,
       delivery_service_area_name, delivery_address, recipient_name, delivery_source
FROM commerce.customer_orders WHERE provider_subject = $1 ORDER BY id;

-- name: GetCustomerOrder :one
SELECT id, store_id, status, currency, total_minor, revision, delivery_status, payment_status,
       handover_method, delivery_service_area_id, delivery_city_name,
       delivery_service_area_name, delivery_address, recipient_name, delivery_source
FROM commerce.customer_orders WHERE provider_subject = $1 AND id = $2;

-- name: GetCustomerOrderRequestID :one
SELECT commerce.customer_order_request(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid)::bigint AS order_id;

-- name: ListCustomerOrderItems :many
SELECT order_id, item_id, title, unit, unit_price_minor, quantity, line_total_minor
FROM commerce.customer_order_items WHERE provider_subject = $1 AND order_id = $2 ORDER BY item_id;

-- name: CancelCustomerOrder :one
SELECT commerce.cancel_customer_order(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(expected)::bigint)::bigint AS revision;

-- name: ListStoreOrders :many
SELECT id, store_id, status, currency, total_minor, revision, delivery_status,
       handover_method, delivery_service_area_id, delivery_city_name,
       delivery_service_area_name, delivery_address, recipient_name, delivery_source
FROM commerce.store_orders WHERE provider_subject = $1 AND store_id = $2 ORDER BY id;

-- name: GetStoreOrder :one
SELECT id, store_id, status, currency, total_minor, revision, delivery_status,
       handover_method, delivery_service_area_id, delivery_city_name,
       delivery_service_area_name, delivery_address, recipient_name, delivery_source
FROM commerce.store_orders WHERE provider_subject = $1 AND store_id = $2 AND id = $3;

-- name: ListStoreOrderItems :many
SELECT order_id, item_id, title, unit, unit_price_minor, quantity, line_total_minor
FROM commerce.store_order_items WHERE provider_subject = $1 AND store_id = $2 AND order_id = $3 ORDER BY item_id;

-- name: TransitionStoreOrder :one
SELECT commerce.transition_store_order(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_order)::bigint, sqlc.arg(expected)::bigint, sqlc.arg(action)::text)::bigint AS revision;

-- name: SaveCheckoutAttempt :one
SELECT commerce.save_checkout_attempt(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid, sqlc.arg(reviewed)::jsonb)::bigint AS result;

-- name: ActiveCheckoutAttempt :one
SELECT commerce.active_checkout_attempt(sqlc.arg(subject)::uuid, sqlc.arg(include_handover)::boolean)::jsonb AS attempt;

-- name: GuardCheckoutAttempt :one
SELECT commerce.guard_checkout_attempt(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid, sqlc.arg(reviewed)::jsonb)::bigint AS result;

-- name: CloseCheckoutAttempt :one
SELECT commerce.close_checkout_attempt(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid)::bigint AS result;

-- name: ListCheckoutAttempts :one
SELECT commerce.list_checkout_attempts(sqlc.arg(subject)::uuid)::jsonb AS attempts;

-- name: SaveCheckoutJourneyStore :one
SELECT commerce.save_checkout_journey_store(sqlc.arg(subject)::uuid, sqlc.arg(journey_key)::uuid,
 sqlc.arg(request_key)::uuid, sqlc.arg(reviewed)::jsonb)::bigint AS result;

-- name: ReadCheckoutJourney :one
SELECT commerce.read_checkout_journey(sqlc.arg(subject)::uuid, sqlc.narg(journey_key)::uuid)::jsonb AS journey;

-- name: ListCheckoutJourneys :one
SELECT commerce.list_checkout_journeys(sqlc.arg(subject)::uuid, sqlc.arg(requested_limit)::integer,
 sqlc.narg(before_journey)::uuid)::jsonb AS journeys;
