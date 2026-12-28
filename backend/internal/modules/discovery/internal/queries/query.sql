-- name: FavoriteState :one
SELECT discovery.favorite_state(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(desired)::boolean)::jsonb AS result;
-- name: SelectFavorites :one
SELECT discovery.select_favorites(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,
 sqlc.narg(store_ids)::bigint[])::jsonb AS result;

-- name: OrderStoreRating :one
SELECT discovery.order_store_rating(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(desired)::integer)::jsonb AS result;
-- name: StoreRating :one
SELECT discovery.store_rating(sqlc.arg(target)::bigint)::jsonb AS result;

-- name: CustomerReview :one
SELECT discovery.customer_review(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(submitted)::text)::jsonb AS result;
-- name: ReviewQueue :one
SELECT discovery.review_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;
-- name: DecideReview :one
SELECT discovery.decide_review(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(decision)::text,sqlc.arg(note)::text)::jsonb AS result;
-- name: PublicReviews :one
SELECT discovery.public_reviews(sqlc.arg(target)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: OfferFavoriteState :one
SELECT discovery.offer_favorite_state(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(desired)::boolean)::jsonb AS result;
-- name: SelectOfferFavorites :one
SELECT discovery.select_offer_favorites(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,
 sqlc.narg(offer_ids)::bigint[],sqlc.narg(store_id)::bigint)::jsonb AS result;
-- name: PopularOffers :one
SELECT discovery.popular_offers(sqlc.arg(store_id)::bigint)::jsonb AS result;

-- name: ShoppingLists :one
SELECT discovery.shopping_lists(sqlc.arg(subject)::uuid,sqlc.narg(expected)::bigint,sqlc.narg(desired)::jsonb)::jsonb AS result;
