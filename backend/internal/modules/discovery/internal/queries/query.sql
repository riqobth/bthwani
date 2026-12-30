-- name: FavoriteState :one
SELECT discovery.favorite_state(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(desired)::boolean)::jsonb AS result;
-- name: SelectFavorites :one
SELECT discovery.select_favorites(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,
 sqlc.narg(store_ids)::bigint[])::jsonb AS result;

-- name: OrderStoreRating :one
SELECT discovery.order_store_rating(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(desired)::integer,sqlc.narg(expected)::bigint)::jsonb AS result;
-- name: StoreRating :one
SELECT discovery.store_rating(sqlc.arg(target)::bigint)::jsonb AS result;

-- name: CustomerReview :one
SELECT discovery.customer_review(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(submitted)::text)::jsonb AS result;
-- name: ReviewQueue :one
SELECT discovery.review_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;
-- name: EditCustomerReview :one
SELECT discovery.edit_customer_review(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,sqlc.arg(submitted)::text)::jsonb AS result;
-- name: DecideReview :one
SELECT discovery.decide_review(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,sqlc.arg(decision)::text,sqlc.arg(note)::text)::jsonb AS result;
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

-- name: PublishedReviewQueue :one
SELECT discovery.published_review_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReviewLifecycle :one
SELECT discovery.review_lifecycle(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(store)::bigint,sqlc.arg(expected)::bigint,sqlc.arg(action)::text,sqlc.arg(body)::text)::jsonb AS result;

-- name: MerchantReviews :one
SELECT discovery.merchant_reviews(sqlc.arg(subject)::uuid,sqlc.arg(store)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReviewReportQueue :one
SELECT discovery.review_report_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ResolveReviewReport :one
SELECT discovery.resolve_review_report(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(note)::text)::jsonb AS result;

-- name: OrderProductRatings :one
SELECT discovery.order_product_ratings(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(product)::bigint,sqlc.narg(desired)::integer,sqlc.narg(expected)::bigint)::jsonb AS result;

-- name: OfferProductRating :one
SELECT discovery.offer_product_rating(sqlc.arg(target)::bigint)::jsonb AS result;

-- name: OrderDeliveryRating :one
SELECT discovery.order_delivery_rating(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(desired)::integer,sqlc.narg(expected)::bigint)::jsonb AS result;

-- name: CaptainDeliveryRating :one
SELECT discovery.captain_delivery_rating(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ReviewPhoto :one
SELECT discovery.review_photo(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(mode)::text,
 sqlc.arg(action)::text,sqlc.narg(request)::uuid,sqlc.narg(expected)::bigint,sqlc.narg(text_revision)::bigint,
 sqlc.narg(content)::bytea,sqlc.narg(note)::text)::jsonb AS result;

-- name: ReviewPhotoImage :one
SELECT discovery.review_photo_image(sqlc.narg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(mode)::text,
 sqlc.arg(kind)::text,sqlc.narg(expected)::bigint)::bytea AS result;

-- name: ReviewPhotoQueue :one
SELECT discovery.review_photo_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ProductReviewPhoto :one
SELECT discovery.product_review_photo(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(product)::bigint,
 sqlc.arg(mode)::text,sqlc.arg(action)::text,sqlc.narg(request)::uuid,sqlc.narg(expected)::bigint,
 sqlc.narg(text_revision)::bigint,sqlc.narg(content)::bytea,sqlc.narg(note)::text,sqlc.narg(consent)::boolean)::jsonb AS result;

-- name: ProductReviewPhotoImage :one
SELECT discovery.product_review_photo_image(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(product)::bigint,
 sqlc.arg(mode)::text,sqlc.arg(kind)::text,sqlc.narg(expected)::bigint)::bytea AS result;

-- name: ProductReviewPhotoQueue :one
SELECT discovery.product_review_photo_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: PublicProductReviewPhotos :one
SELECT discovery.public_product_review_photos(sqlc.arg(offer)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: PublicProductReviewPhotoImage :one
SELECT discovery.public_product_review_photo_image(sqlc.arg(offer)::bigint,sqlc.arg(target)::bigint)::bytea AS result;

-- name: ReviewPhotoTakedowns :one
SELECT discovery.review_photo_takedowns(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;
