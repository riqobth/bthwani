-- name: PublicOfferPage :one
SELECT reservations.public_offer_page(
 sqlc.arg(after_id)::bigint,sqlc.narg(category_id)::bigint,sqlc.narg(city)::text,
 sqlc.narg(mode)::text,sqlc.narg(currency)::text,sqlc.narg(query)::text)::jsonb AS result;

-- name: PublicOfferDetail :one
SELECT reservations.public_offer_detail(sqlc.arg(offer_id)::bigint)::jsonb AS result;

-- name: PublicOfferAvailability :one
SELECT reservations.public_offer_availability(sqlc.arg(offer_id)::bigint,sqlc.arg(mode)::text,
 sqlc.narg(start_date)::text,sqlc.narg(end_date)::text,sqlc.narg(start_local)::text,
 sqlc.arg(quantity)::integer)::jsonb AS result;

-- name: StoreWorkspace :one
SELECT reservations.store_workspace(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: CustomerReservationPage :one
SELECT reservations.customer_reservation_page(sqlc.arg(subject)::uuid,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: CreateBlock :one
SELECT reservations.create_block(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(offer_id)::bigint,
 sqlc.arg(command)::uuid,sqlc.arg(body)::jsonb)::jsonb AS result;

-- name: RemoveBlock :one
SELECT reservations.remove_block(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(offer_id)::bigint,
 sqlc.arg(block_id)::bigint,sqlc.arg(command)::uuid,sqlc.arg(body)::jsonb)::jsonb AS result;

-- name: CreateOffer :one
SELECT reservations.create_offer(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(command)::uuid,sqlc.arg(body)::jsonb)::jsonb AS result;

-- name: UpdateOffer :one
SELECT reservations.update_offer(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(offer_id)::bigint,
 sqlc.arg(command)::uuid,sqlc.arg(body)::jsonb)::jsonb AS result;

-- name: CreateReservation :one
SELECT reservations.create_reservation(sqlc.arg(subject)::uuid,sqlc.arg(command)::uuid,sqlc.arg(body)::jsonb)::jsonb AS result;

-- name: CancelCustomerReservation :one
SELECT reservations.cancel_customer_reservation(sqlc.arg(subject)::uuid,sqlc.arg(reservation_id)::bigint,
 sqlc.arg(command)::uuid,sqlc.arg(body)::jsonb)::jsonb AS result;

-- name: DecideStoreReservation :one
SELECT reservations.decide_store_reservation(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(reservation_id)::bigint,sqlc.arg(command)::uuid,sqlc.arg(body)::jsonb)::jsonb AS result;
