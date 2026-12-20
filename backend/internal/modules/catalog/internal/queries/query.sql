-- name: ListOwnerItems :many
SELECT id, store_id, coalesce(title,'')::text AS title, unit, price_minor, currency, stock_qty, available, revision, shared_variant_id
FROM catalog.owner_items WHERE provider_subject = $1 AND store_id = $2 ORDER BY id;

-- name: GetOwnerItem :one
SELECT id, store_id, coalesce(title,'')::text AS title, unit, price_minor, currency, stock_qty, available, revision, shared_variant_id
FROM catalog.owner_items WHERE provider_subject = $1 AND store_id = $2 AND id = $3;

-- name: CreateCatalogItem :one
SELECT catalog.create_item(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid, sqlc.arg(title)::text, sqlc.arg(unit)::text,
 sqlc.arg(price_minor)::bigint, sqlc.arg(currency)::text,
 sqlc.arg(stock_qty)::integer, sqlc.arg(available)::boolean)::bigint AS item_id;

-- name: UpdateCatalogItem :one
SELECT catalog.update_item(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint, sqlc.arg(expected)::bigint,
 sqlc.arg(title)::text, sqlc.arg(unit)::text,
 sqlc.arg(price_minor)::bigint, sqlc.arg(currency)::text,
 sqlc.arg(stock_qty)::integer, sqlc.arg(available)::boolean)::bigint AS revision;

-- name: ListPublicStoreItems :many
SELECT id, store_id, coalesce(title,'')::text AS title, unit, price_minor, currency, stock_qty
FROM catalog.public_store_items WHERE store_id = $1 ORDER BY id;

-- name: GetOwnerStockDetail :one
SELECT inventory.owner_stock_detail(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint)::jsonb AS detail;

-- name: GetOwnerStockMovements :one
SELECT inventory.owner_stock_movements(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(before_id)::bigint)::jsonb AS page;

-- name: GetOwnerStockReservations :one
SELECT inventory.owner_stock_reservations(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(before_order)::bigint)::jsonb AS page;

-- name: CreateSharedOffer :one
SELECT catalog.create_shared_offer(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(expected)::bigint,
 sqlc.arg(price_minor)::bigint,sqlc.arg(currency)::text,sqlc.arg(available)::boolean)::bigint AS item_id;

-- name: GetOwnerPrivateCreation :one
SELECT catalog.owner_private_creation(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(request_key)::uuid)::jsonb AS receipt;

-- name: GetOwnerStockLocations :one
SELECT inventory.owner_stock_locations(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint)::jsonb AS detail;

-- name: TransferOwnerBranchStock :one
SELECT inventory.transfer_branch_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(branch)::uuid,
 sqlc.arg(flow)::text,sqlc.arg(units)::integer,sqlc.arg(expected)::bigint)::jsonb AS receipt;

-- name: PublicCatalogueWithPickup :one
SELECT catalog.public_catalogue_with_pickup(sqlc.arg(target_store)::bigint)::jsonb AS catalogue;

-- name: GetOwnerGTIN :one
SELECT coalesce(catalog.owner_gtin(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint),'!')::text AS gtin;
-- name: SetOwnerGTIN :one
SELECT catalog.set_owner_gtin(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint,
 sqlc.arg(expected)::text,sqlc.arg(next_code)::text)::integer AS status;
-- name: FindOwnerGTIN :many
SELECT catalog.owner_gtin_items(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(code)::text)::bigint AS item_id;

-- name: PublicGTINCatalogue :one
SELECT catalog.public_gtin_catalogue(sqlc.arg(target_store)::bigint,sqlc.arg(code)::text,
 sqlc.arg(include_pickup)::boolean)::jsonb AS catalogue;

-- name: OwnerImage :one
SELECT coalesce(catalog.owner_image(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint),'\x'::bytea)::bytea AS content;
-- name: SetOwnerImage :one
SELECT catalog.set_owner_image(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint,
 sqlc.arg(expected)::text,sqlc.arg(content)::bytea)::integer AS status;
-- name: PublicItemImages :one
SELECT catalog.public_item_images(sqlc.arg(target_store)::bigint)::jsonb AS images;
-- name: PublicItemImage :one
SELECT coalesce(catalog.public_item_image(sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint,sqlc.arg(version)::text),'\x'::bytea)::bytea AS content;

-- name: PublicCataloguePage :one
SELECT catalog.public_catalogue_page(sqlc.arg(target_store)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS catalogue;

-- name: PublicItemImagesFor :one
SELECT catalog.public_item_images_for(sqlc.arg(target_store)::bigint,sqlc.arg(items)::bigint[])::jsonb AS images;

-- name: CountCentralStock :one
SELECT inventory.count_central_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,
 sqlc.arg(expected_movement)::bigint,sqlc.arg(physical)::integer)::jsonb AS receipt;

-- name: CountBranchStock :one
SELECT inventory.count_branch_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,
 sqlc.arg(branch)::uuid,sqlc.arg(expected_movement)::bigint,sqlc.arg(physical)::integer)::jsonb AS receipt;

-- name: ReceiveStock :one
SELECT inventory.receive_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,
 sqlc.arg(units)::integer,sqlc.arg(reference)::text)::jsonb AS receipt;

-- name: ReceiveBranchStock :one
SELECT inventory.receive_branch_stock(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,
 sqlc.arg(branch)::uuid,sqlc.arg(units)::integer,sqlc.arg(reference)::text)::jsonb AS receipt;

-- name: OperatorSharedCatalogue :one
SELECT catalog.shared_catalogue_page(sqlc.arg(subject)::uuid,NULL::bigint,sqlc.arg(term)::text,sqlc.arg(after_id)::bigint)::jsonb AS page;

-- name: StoreSharedCatalogue :one
SELECT catalog.shared_catalogue_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(term)::text,sqlc.arg(after_id)::bigint)::jsonb AS page;

-- name: SaveSharedProduct :one
SELECT catalog.save_shared_product(sqlc.arg(subject)::uuid,sqlc.arg(product)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(title)::text,sqlc.arg(brand)::text,sqlc.arg(label)::text,sqlc.arg(attributes)::jsonb,sqlc.arg(gtin)::text)::jsonb AS result;

-- name: UpdateSharedProduct :one
SELECT catalog.update_shared_product(sqlc.arg(subject)::uuid,sqlc.arg(product)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(title)::text,sqlc.arg(brand)::text)::jsonb AS result;

-- name: CreateSharedCatalogueOffer :one
SELECT catalog.create_shared_catalogue_offer(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(variant)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(unit)::text,sqlc.arg(price)::bigint,
 sqlc.arg(currency)::text,sqlc.arg(quantity)::integer,sqlc.arg(available)::boolean)::jsonb AS result;

-- name: UpdateSharedVariant :one
SELECT catalog.update_shared_variant(sqlc.arg(subject)::uuid,sqlc.arg(variant)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(label)::text,sqlc.arg(attributes)::jsonb,sqlc.arg(gtin)::text)::jsonb AS result;

-- name: SharedVariantStores :one
SELECT catalog.shared_variant_stores(sqlc.arg(subject)::uuid,sqlc.arg(variant)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: LinkSharedIdentity :one
SELECT catalog.link_shared_identity(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint,
 sqlc.arg(variant)::bigint,sqlc.arg(expected)::bigint)::jsonb AS result;
