-- name: ListOwnerItems :many
SELECT id, store_id, coalesce(title,'')::text AS title, unit, price_minor, currency, stock_qty, available, revision, shared_variant_id
FROM catalog.owner_items WHERE provider_subject = $1 AND store_id = $2 ORDER BY id;

-- name: GetOwnerItem :one
SELECT id, store_id, coalesce(title,'')::text AS title, unit, price_minor, currency, stock_qty, available, revision, shared_variant_id
FROM catalog.owner_items WHERE provider_subject = $1 AND store_id = $2 AND id = $3;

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
-- name: FindOwnerGTIN :many
SELECT catalog.owner_gtin_items(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(code)::text)::bigint AS item_id;

-- name: PublicGTINCatalogue :one
SELECT catalog.public_gtin_catalogue(sqlc.arg(target_store)::bigint,sqlc.arg(code)::text,
 sqlc.arg(include_pickup)::boolean)::jsonb AS catalogue;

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

-- name: ReviewSharedCatalogue :one
SELECT catalog.review_shared_catalogue(sqlc.arg(subject)::uuid,sqlc.arg(title)::text,sqlc.arg(brand)::text,
 sqlc.arg(label)::text,sqlc.arg(gtin)::text,sqlc.arg(excluded)::bigint)::jsonb AS result;

-- name: OperatorVariantImage :one
SELECT catalog.operator_variant_image(sqlc.arg(subject)::uuid,sqlc.arg(variant)::bigint)::jsonb AS result;

-- name: SetOperatorVariantImage :one
SELECT catalog.set_operator_variant_image(sqlc.arg(subject)::uuid,sqlc.arg(variant)::bigint,
 sqlc.arg(expected)::text,sqlc.arg(content)::bytea)::integer AS status;

-- name: OperatorLegacyCatalogue :one
SELECT catalog.operator_legacy_catalogue(sqlc.arg(subject)::uuid,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: OperatorLinkSharedIdentity :one
SELECT catalog.operator_link_shared_identity(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(variant)::bigint,sqlc.arg(expected)::bigint)::jsonb AS result;

-- name: SubmitCatalogueProposal :one
SELECT catalog.submit_proposal(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(request_id)::uuid,
 sqlc.arg(scope)::text,sqlc.arg(title)::text,sqlc.arg(brand)::text,sqlc.arg(label)::text,
 sqlc.arg(attributes)::jsonb,sqlc.arg(gtin)::text)::jsonb AS result;

-- name: CatalogueProposalPage :one
SELECT catalog.proposal_page(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: ResolveCatalogueProposal :one
SELECT catalog.resolve_proposal(sqlc.arg(subject)::uuid,sqlc.arg(proposal_id)::bigint,
 sqlc.arg(action)::text,sqlc.arg(variant)::bigint,sqlc.arg(note)::text)::jsonb AS result;

-- name: CatalogueProposalCandidates :one
SELECT catalog.proposal_candidates(sqlc.arg(subject)::uuid,sqlc.arg(proposal_id)::bigint,
 sqlc.arg(term)::text,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: RequestCataloguePromotion :one
SELECT catalog.request_promotion(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(request_id)::uuid,
 sqlc.arg(variant_id)::bigint,sqlc.arg(consent)::boolean)::jsonb AS result;

-- name: OperatorCatalogueProposalPage :one
SELECT catalog.proposal_page(sqlc.arg(subject)::uuid,NULL::bigint,sqlc.arg(after_id)::bigint,sqlc.arg(pending)::boolean)::jsonb AS result;

-- name: CreatePurchaseOrder :one
SELECT inventory.create_purchase_order(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(supplier)::text,sqlc.arg(units)::integer)::jsonb AS result;

-- name: PurchaseOrderPage :one
SELECT inventory.purchase_order_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.narg(before_id)::uuid)::jsonb AS result;

-- name: ReceivePurchaseOrder :one
SELECT inventory.receive_purchase_order(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_offer)::bigint,
 sqlc.arg(order_key)::uuid,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.narg(branch)::uuid,
 sqlc.arg(units)::integer,sqlc.arg(reference)::text)::jsonb AS result;

-- name: RecordStockShipment :one
SELECT inventory.record_stock_shipment(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.narg(shipment_key)::uuid,
 sqlc.narg(stock)::uuid,sqlc.narg(branch)::uuid,sqlc.arg(action)::text,sqlc.arg(units)::integer,
 sqlc.arg(reference)::text)::jsonb AS result;

-- name: StockShipmentPage :one
SELECT inventory.shipment_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.narg(before_id)::uuid)::jsonb AS result;

-- name: StockShipmentEvents :one
SELECT inventory.shipment_events(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(shipment)::uuid,sqlc.narg(before_id)::uuid)::jsonb AS result;

-- name: CreateSupplier :one
SELECT inventory.create_supplier(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(name)::text)::jsonb AS result;
-- name: SupplierPage :one
SELECT inventory.supplier_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.narg(after_id)::uuid)::jsonb AS result;
-- name: SetSupplierActive :one
SELECT inventory.set_supplier_active(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(supplier)::uuid,
 sqlc.arg(expected)::bigint,sqlc.arg(enabled)::boolean)::jsonb AS result;
-- name: CreateSupplierPurchase :one
SELECT inventory.create_supplier_purchase(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_offer)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(supplier)::uuid,sqlc.arg(name)::text,sqlc.arg(units)::integer)::jsonb AS result;

-- name: CreatePurchaseBatch :one
SELECT inventory.create_purchase_batch(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(supplier)::uuid,sqlc.arg(lines)::jsonb)::jsonb AS batch;

-- name: PurchaseBatchPage :one
SELECT inventory.purchase_batch_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(before_id)::uuid)::jsonb AS batches;

-- name: ReceivePurchaseLot :one
SELECT inventory.receive_purchase_lot(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_offer)::bigint,
 sqlc.arg(order_key)::uuid,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.narg(branch)::uuid,
 sqlc.arg(units)::integer,sqlc.arg(reference)::text,sqlc.arg(lot_code)::text,sqlc.narg(expires_on)::date)::jsonb AS receipt;

-- name: PurchaseLotPage :one
SELECT inventory.purchase_lot_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.narg(before_id)::uuid)::jsonb AS lots;

-- name: CancelPurchaseOrder :one
SELECT inventory.cancel_purchase_order(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(order_key)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(target_stock)::uuid,sqlc.arg(expected_units)::integer)::jsonb AS cancellation;

-- name: RejectPurchaseDelivery :one
SELECT inventory.reject_purchase_delivery(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(order_key)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(target_stock)::uuid,sqlc.arg(units)::integer,sqlc.arg(reference)::text,sqlc.arg(reason)::text)::jsonb AS rejection;

-- name: PurchaseRejectionPage :one
SELECT inventory.purchase_rejection_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(order_key)::uuid,sqlc.narg(before_key)::uuid)::jsonb AS rejections;

-- name: PurchaseLotSearch :one
SELECT inventory.purchase_lot_search(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(code)::text,sqlc.narg(before_id)::uuid)::jsonb AS lots;

-- name: OwnerStockLotPage :one
SELECT inventory.owner_stock_lot_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.narg(before_id)::uuid)::jsonb AS lots;

-- name: AdjustStockLot :one
SELECT inventory.adjust_stock_lot(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(stock)::uuid,sqlc.arg(lot)::uuid,
 sqlc.arg(expected)::integer,sqlc.arg(units)::integer,sqlc.arg(reason)::text)::jsonb AS receipt;

-- name: OwnerOrderStockReview :one
SELECT inventory.owner_order_stock_review(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_order)::bigint, sqlc.narg(after_id)::uuid)::jsonb AS review;

-- name: OwnerBundleAvailability :one
SELECT inventory.owner_bundle_availability(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(items)::bigint[],sqlc.arg(units)::integer[])::jsonb AS result;

-- name: SaveBundleRecipe :one
SELECT catalog.save_bundle_recipe(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(recipe_name)::text,sqlc.arg(items)::bigint[],sqlc.arg(units)::integer[])::jsonb AS result;

-- name: ListBundleRecipes :one
SELECT catalog.list_bundle_recipes(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(after_id)::uuid)::jsonb AS result;

-- name: BundlePublication :one
SELECT catalog.bundle_publication(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(recipe)::uuid)::jsonb AS result;

-- name: SetBundlePublication :one
SELECT catalog.set_bundle_publication(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(recipe)::uuid,
 sqlc.arg(request_key)::uuid,sqlc.arg(expected)::integer,sqlc.arg(desired)::boolean)::jsonb AS result;

-- name: PublicBundleRecipes :one
SELECT catalog.public_bundle_recipes(sqlc.arg(target_store)::bigint,sqlc.narg(after_id)::uuid)::jsonb AS result;

-- name: AssembleBundle :one
SELECT inventory.assemble_bundle(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(recipe)::uuid,sqlc.arg(output_item)::bigint,sqlc.arg(bundles)::integer)::jsonb AS result;

-- name: OwnerBundleAssembly :one
SELECT inventory.owner_bundle_assembly(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: OwnerShipmentExpiryReview :one
SELECT inventory.owner_shipment_expiry_review(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_offer)::bigint,sqlc.arg(shipment)::uuid,sqlc.narg(after_id)::uuid)::jsonb AS result;
