-- name: ListAccessibleStores :many
SELECT s.id, s.name FROM merchants.stores s
JOIN merchants.store_owners o ON o.store_id = s.id
JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
JOIN identity.store_access_grants g ON g.store_id = s.id
WHERE g.person_id = $1 AND g.revoked_at IS NULL ORDER BY s.id;
-- name: GetAccessibleStore :one
SELECT s.id, s.name FROM merchants.stores s
JOIN merchants.store_owners o ON o.store_id = s.id
JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
JOIN identity.store_access_grants g ON g.store_id = s.id
WHERE g.person_id = $1 AND s.id = $2 AND g.revoked_at IS NULL;

-- name: CreateStoreDraft :one
SELECT merchants.create_draft(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid, sqlc.arg(display_name)::text)::bigint AS store_id;

-- name: OwnerDraft :one
SELECT name, city, address, activity::text AS activity, stage, revision, category_id, draft_latitude, draft_longitude, publish_location
FROM merchants.owner_drafts WHERE provider_subject=$1 AND id=$2;

-- name: SaveDraft :one
SELECT merchants.save_draft_location_profile(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(display_name)::text,sqlc.arg(city)::text,
 sqlc.arg(address)::text,sqlc.narg(category_id)::bigint,sqlc.arg(stage)::text,sqlc.narg(latitude)::double precision,sqlc.narg(longitude)::double precision,sqlc.arg(publish_location)::boolean)::bigint AS revision;

-- name: ListStoreSubmissions :many
SELECT id, name, city, address, activity::text AS activity, stage, revision, review_note, category_id, draft_latitude, draft_longitude, publish_location
FROM operators.submitted_stores ORDER BY id;

-- name: GetReviewableStore :one
SELECT id, name, city, address, activity::text AS activity, stage, revision, review_note, category_id, draft_latitude, draft_longitude, publish_location
FROM operators.reviewable_stores WHERE id = $1;

-- name: ReviewSubmission :one
SELECT merchants.review_submission_with_location(sqlc.arg(operator_subject)::uuid, sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint, sqlc.arg(decision)::text, sqlc.arg(note)::text)::bigint AS revision;

-- name: ListDiscoverableStores :many
SELECT p.id, p.name, p.city, p.address, p.activity, coalesce(p.accepting_orders,false)::boolean AS accepting_orders, coalesce(p.pause_reason,'')::text AS pause_reason, p.pickup_enabled, p.delivery_enabled, p.schedule_enabled, p.open_now, p.time_zone, p.weekly_hours, p.service_areas::text AS service_areas, p.store_delivery_enabled, p.platform_delivery_enabled,
discovery.store_rating(p.id)::text AS rating_json,p.category_id,dates.published_at,location.latitude,location.longitude
FROM merchants.discoverable_stores p JOIN merchants.public_store_publication_dates dates ON dates.id=p.id
LEFT JOIN merchants.public_store_discovery_locations location ON location.id=p.id ORDER BY p.id;

-- name: GetPublishedStore :one
SELECT store.id, store.name, store.city, store.address, store.activity, coalesce(store.accepting_orders,false)::boolean AS accepting_orders, coalesce(store.pause_reason,'')::text AS pause_reason, store.pickup_enabled, store.delivery_enabled, store.schedule_enabled, store.open_now, store.time_zone, store.weekly_hours, store.service_areas::text AS service_areas, store.store_delivery_enabled, store.platform_delivery_enabled,
CASE WHEN sqlc.arg(include_next_opening)::boolean THEN
 coalesce(to_char(merchants.next_store_opening(store.id, statement_timestamp()) AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), '')
 ELSE '' END::text AS next_opening_at,
EXISTS(SELECT FROM merchants.search_indexable_stores indexed WHERE indexed.id=store.id) AS indexable,
coalesce((SELECT page->>'arabic' FROM jsonb_array_elements(content.store_pages(NULL::uuid,store.id,true)) page
 WHERE page->>'kind'='about'),'')::text AS about_ar,
discovery.store_rating(store.id)::text AS rating_json,store.category_id,dates.published_at,location.latitude,location.longitude
FROM merchants.published_stores store JOIN merchants.public_store_publication_dates dates ON dates.id=store.id
LEFT JOIN merchants.public_store_discovery_locations location ON location.id=store.id WHERE store.id = $1;

-- name: GetOwnerAvailability :one
SELECT accepting_orders, pause_reason, revision, pickup_enabled, delivery_enabled, schedule_enabled, open_now, time_zone, weekly_hours, closed_dates::text, service_areas::text, store_delivery_enabled, platform_delivery_enabled, platform_city_id, outside_platform_hours_policy
FROM merchants.owner_availability WHERE provider_subject = $1 AND store_id = $2;

-- name: SetStoreAvailability :one
SELECT merchants.set_store_availability_with_city(sqlc.arg(subject)::uuid, sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint, sqlc.arg(accepting)::boolean, sqlc.arg(reason)::text,
 sqlc.arg(pickup)::boolean, sqlc.arg(delivery)::boolean,
 sqlc.narg(schedule_enabled)::boolean, sqlc.narg(weekly_hours)::jsonb,
 sqlc.narg(closed_dates)::jsonb, sqlc.narg(service_area_ids)::bigint[],
 sqlc.narg(store_delivery_enabled)::boolean, sqlc.narg(platform_delivery_enabled)::boolean,
 sqlc.narg(platform_city_id)::bigint, sqlc.narg(outside_platform_hours_policy)::text)::bigint AS revision;

-- name: IsStoreOwner :one
SELECT EXISTS(
    SELECT 1 FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = $1 AND o.store_id = $2
)::boolean AS owned;

-- name: ListStoreBranches :one
SELECT merchants.list_store_branches(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint)::jsonb AS branches;

-- name: SaveStoreBranch :one
SELECT merchants.save_pickup_branch(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(branch_id)::uuid,
 sqlc.arg(expected)::bigint,sqlc.arg(branch_name)::text,sqlc.arg(street)::text,
 sqlc.arg(area)::bigint,sqlc.arg(enabled)::boolean,sqlc.narg(pickup_public)::boolean)::jsonb AS branch;

-- name: PublicPickupLocations :one
SELECT merchants.public_pickup_locations(sqlc.arg(target_store)::bigint)::jsonb AS locations;

-- name: ReadStoreAppearance :one
SELECT merchants.read_appearance(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(operator_mode)::boolean)::jsonb AS result;

-- name: ChangeStoreAppearance :one
SELECT merchants.change_appearance(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(operator_mode)::boolean,
 sqlc.arg(expected)::bigint,sqlc.arg(command)::text,sqlc.narg(value)::jsonb,sqlc.narg(restore)::bigint)::jsonb AS result;

-- name: PublicStoreAppearance :one
SELECT merchants.public_appearance(sqlc.arg(target)::bigint)::jsonb AS result;

-- name: GetMarketplaceConsent :one
SELECT marketplace_consent,consent_revision
FROM merchants.owner_marketplace_consent WHERE provider_subject=$1 AND store_id=$2;

-- name: SetMarketplaceConsent :one
SELECT merchants.set_marketplace_consent(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(allowed)::boolean)::bigint AS revision;

-- name: PreviewStoreSchedule :one
SELECT merchants.preview_store_schedule(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(enabled)::boolean,sqlc.arg(hours)::jsonb,sqlc.arg(closures)::jsonb,sqlc.arg(instant)::timestamptz)::jsonb AS result;

-- name: PreviewStoreArea :one
SELECT merchants.preview_store_area(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(area)::bigint,sqlc.arg(proposed)::bigint[])::jsonb AS result;

-- name: PreviewBranchPickup :one
SELECT merchants.preview_branch_pickup(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(branch)::uuid,sqlc.arg(area)::bigint,sqlc.arg(enabled)::boolean,sqlc.arg(public_address)::boolean)::jsonb AS result;

-- name: ListOperatorPublishedStores :many
SELECT r.id, r.name, r.city, r.address, r.activity::text AS activity, r.stage, r.revision, r.review_note, r.category_id, r.draft_latitude, r.draft_longitude, r.publish_location
FROM operators.reviewable_stores r
WHERE r.stage = 'published'
ORDER BY r.id;

-- name: GetStoreSearchIndexing :one
SELECT search_indexing_enabled,search_indexing_revision
FROM merchants.owner_store_publication_settings WHERE provider_subject=$1 AND store_id=$2;

-- name: SetStoreSearchIndexing :one
SELECT merchants.set_store_search_indexing(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(enabled)::boolean)::bigint AS revision;

-- name: DiscoveryCategoryPage :one
SELECT merchants.discovery_category_page(sqlc.narg(subject)::uuid,sqlc.arg(include_inactive)::boolean)::jsonb AS result;
-- name: ManageDiscoveryCategory :one
SELECT merchants.manage_discovery_category(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(request_key)::uuid,
 sqlc.narg(expected)::bigint,sqlc.arg(payload)::jsonb)::jsonb AS result;
-- name: StoreCategoryAssignments :one
SELECT merchants.store_category_assignments(sqlc.arg(subject)::uuid,sqlc.arg(after_id)::bigint)::jsonb AS result;
-- name: AssignStoreCategory :one
SELECT merchants.assign_store_category(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(category_id)::bigint)::jsonb AS result;
-- name: OrderDiscoveryCategories :one
SELECT merchants.order_discovery_categories(sqlc.arg(subject)::uuid,sqlc.arg(ordered)::jsonb)::jsonb AS result;
-- name: StoreReservationCategoryAssignments :one
SELECT merchants.store_reservation_category_assignments(sqlc.arg(subject)::uuid,sqlc.arg(after_id)::bigint)::jsonb AS result;
-- name: AssignStoreReservationCategory :one
SELECT merchants.assign_store_reservation_category(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.narg(category_id)::bigint)::jsonb AS result;

-- name: ReadStoreMedia :one
SELECT merchants.read_store_media(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(operator_mode)::boolean)::jsonb AS result;

-- name: ChangeStoreMedia :one
SELECT merchants.change_store_media(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(operator_mode)::boolean,
 sqlc.arg(expected)::bigint,sqlc.arg(command)::text,sqlc.narg(value)::jsonb,sqlc.narg(image)::bytea,sqlc.narg(restore)::bigint)::jsonb AS result;

-- name: PublicStoreMedia :one
SELECT merchants.public_store_media(sqlc.arg(targets)::bigint[])::jsonb AS result;

-- name: PublicStoreMediaImage :one
SELECT merchants.public_store_media_image(sqlc.arg(target)::bigint,sqlc.arg(kind)::text,sqlc.arg(digest)::text)::bytea AS image;

-- name: StoreMediaRevision :one
SELECT merchants.store_media_revision(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(revision)::bigint)::jsonb AS result;

-- name: GetStoreDiscoveryLocation :one
SELECT city,address,profile_revision,revision,latitude,longitude,pending_latitude,pending_longitude
FROM merchants.owner_store_discovery_locations WHERE provider_subject=sqlc.arg(subject)::uuid AND store_id=sqlc.arg(target)::bigint;

-- name: SetStoreDiscoveryLocation :one
SELECT merchants.set_store_discovery_location(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(profile)::bigint,sqlc.narg(latitude)::double precision,
 sqlc.narg(longitude)::double precision)::bigint AS revision;

-- name: ReviewStoreDiscoveryLocation :one
SELECT merchants.review_store_discovery_location(sqlc.arg(operator_subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(approve)::boolean,sqlc.arg(reason)::text)::bigint AS revision;

-- name: GetOperatorStoreDiscoveryLocation :one
SELECT city,address,profile_revision,revision,latitude,longitude,pending_latitude,pending_longitude
FROM operators.store_discovery_locations WHERE store_id=sqlc.arg(target)::bigint;

-- name: StoreBusinessLinks :one
SELECT merchants.store_business_links(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS links;

-- name: ChangeStoreBusinessLink :one
SELECT merchants.change_store_business_link(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(other)::bigint,
 sqlc.arg(action)::text,sqlc.arg(expected)::bigint,sqlc.arg(request_key)::uuid)::bigint AS revision;

-- name: RelatedPublicStores :one
SELECT merchants.related_public_stores(sqlc.arg(target)::bigint)::jsonb AS stores;

-- name: GetOperatorDeliveryThresholdPolicy :one
SELECT merchants.operator_delivery_threshold_policy(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: PublishOperatorDeliveryThresholdPolicy :one
SELECT merchants.publish_delivery_threshold_policy(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(expected_version)::bigint,sqlc.arg(allow_store_minimum)::boolean,
 sqlc.arg(allow_store_free_threshold)::boolean)::jsonb AS result;

-- name: GetStoreDeliveryThresholds :one
SELECT merchants.owner_store_delivery_thresholds(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint)::jsonb AS result;

-- name: SaveStoreDeliveryThresholds :one
SELECT merchants.save_store_delivery_thresholds(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(expected_version)::bigint,sqlc.arg(expected_platform_version)::bigint,
 sqlc.narg(currency)::text,sqlc.narg(minimum_minor)::bigint,sqlc.narg(free_threshold_minor)::bigint)::jsonb AS result;

-- name: GetPublicStoreDeliveryThresholds :one
SELECT merchants.public_delivery_thresholds(sqlc.arg(target)::bigint)::jsonb AS result;

-- name: OwnerStoreBusinessContact :one
SELECT merchants.owner_store_business_contact(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: SaveStoreBusinessContact :one
SELECT merchants.set_store_business_contact(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(expected)::bigint,sqlc.arg(contact_only)::boolean,
 sqlc.narg(phone)::text,sqlc.narg(whatsapp)::text)::jsonb AS result;

-- name: PublicStoreBusinessContact :one
SELECT merchants.public_store_business_contact(sqlc.arg(target)::bigint)::jsonb AS result;

-- name: OwnerStorePreparationEstimate :one
SELECT merchants.owner_store_preparation_estimate(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: SaveStorePreparationEstimate :one
SELECT merchants.save_store_preparation_estimate(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(expected)::bigint,sqlc.narg(minutes)::integer)::jsonb AS result;

-- name: PublicStorePreparationEstimate :one
SELECT merchants.public_store_preparation_estimate(sqlc.arg(target)::bigint)::jsonb AS result;

-- name: OperatorStoreSuspension :one
SELECT merchants.operator_store_suspension(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: SetStoreSuspension :one
SELECT merchants.set_store_suspension(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(expected)::bigint,sqlc.arg(state)::text,sqlc.arg(reason)::text)::jsonb AS result;

-- name: OwnerStoreIntakeReadiness :one
SELECT merchants.owner_store_intake_readiness(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS readiness;

-- name: OperatorStoreLocationReviews :one
SELECT merchants.operator_store_location_reviews(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(before)::bigint)::jsonb AS reviews;

-- name: StoreOwnershipStatus :one
SELECT merchants.store_ownership_status(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: StoreOwnershipReceipt :one
SELECT merchants.store_ownership_receipt_read(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: TransferStoreOwnership :one
SELECT merchants.transfer_store_ownership(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(expected)::bigint,sqlc.arg(from_merchant)::bigint,sqlc.arg(to_merchant)::bigint,
 sqlc.arg(evidence)::text::jsonb,sqlc.arg(reason)::text)::jsonb AS result;

-- name: ProposeStoreTransfer :one
SELECT merchants.propose_store_transfer(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(expected)::bigint,sqlc.arg(from_merchant)::bigint,
 sqlc.arg(to_merchant)::bigint,sqlc.arg(from_ref)::uuid,sqlc.arg(to_ref)::uuid,
 sqlc.arg(obligations_ref)::uuid,sqlc.arg(reason)::text,sqlc.arg(snapshot)::text)::jsonb AS result;

-- name: OperatorTransferProposal :one
SELECT merchants.operator_transfer_proposal(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: MerchantTransferProposal :one
SELECT merchants.merchant_transfer_proposal(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: ConsentStoreTransfer :one
SELECT merchants.consent_store_transfer(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: TransferObligationsPreview :one
SELECT merchants.transfer_obligations_preview(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;
