-- name: CatalogOperationalAccess :one
SELECT (catalog.operational_store_actor(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint) IS NOT NULL)::boolean AS allowed;

-- name: ListOwnerItems :many
SELECT id, store_id, coalesce(title,'')::text AS title, unit, price_minor, currency, stock_qty, available, revision, variant_id
FROM catalog.operational_items WHERE provider_subject=sqlc.arg(subject)::uuid AND store_id=sqlc.arg(store_id)::bigint
 AND catalog.operational_store_actor(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint) IS NOT NULL ORDER BY id;

-- name: GetOwnerItem :one
SELECT id, store_id, coalesce(title,'')::text AS title, unit, price_minor, currency, stock_qty, available, revision, variant_id
FROM catalog.operational_items WHERE provider_subject=sqlc.arg(subject)::uuid AND store_id=sqlc.arg(store_id)::bigint AND id=sqlc.arg(item_id)::bigint
 AND catalog.operational_store_actor(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint) IS NOT NULL;

-- name: UpdateCatalogItem :one
SELECT catalog.update_item(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint, sqlc.arg(expected)::bigint,
 sqlc.arg(price_minor)::bigint, sqlc.arg(currency)::text, sqlc.arg(available)::boolean)::bigint AS revision;

-- name: PublicCatalogue :one
SELECT catalog.public_catalogue(sqlc.arg(target_store)::bigint)::jsonb AS catalogue;

-- name: GetOwnerGTIN :one
SELECT coalesce(catalog.owner_gtin(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint),'!')::text AS gtin;

-- name: FindOwnerGTIN :many
SELECT catalog.owner_gtin_items(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(code)::text)::bigint AS item_id;

-- name: PublicGTINCatalogue :one
SELECT catalog.public_gtin_catalogue(sqlc.arg(target_store)::bigint,sqlc.arg(code)::text)::jsonb AS catalogue;

-- name: PublicItemImages :one
SELECT catalog.public_item_images(sqlc.arg(target_store)::bigint)::jsonb AS images;

-- name: PublicItemImage :one
SELECT coalesce(catalog.public_item_image(sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint,sqlc.arg(version)::text),'\x'::bytea)::bytea AS content;

-- name: PublicCataloguePage :one
SELECT catalog.public_catalogue_page(sqlc.arg(target_store)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS catalogue;

-- name: PublicItemImagesFor :one
SELECT catalog.public_item_images_for(sqlc.arg(target_store)::bigint,sqlc.arg(items)::bigint[])::jsonb AS images;

-- name: OperatorCatalogue :one
SELECT catalog.catalogue_page(sqlc.arg(subject)::uuid,NULL::bigint,sqlc.arg(term)::text,sqlc.arg(after_id)::bigint)::jsonb AS page;

-- name: StoreCatalogue :one
SELECT catalog.catalogue_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(term)::text,sqlc.arg(after_id)::bigint)::jsonb AS page;

-- name: AddPublicProductVariant :one
SELECT catalog.add_public_product_variant(sqlc.arg(subject)::uuid,sqlc.arg(product)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(title)::text,sqlc.arg(brand)::text,sqlc.arg(label)::text,sqlc.arg(attributes)::jsonb,sqlc.arg(gtin)::text)::jsonb AS result;

-- name: CreateCategorizedPublicProduct :one
SELECT catalog.create_categorized_public_product(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(category)::bigint,sqlc.arg(title)::text,sqlc.arg(brand)::text,sqlc.arg(label)::text,
 sqlc.arg(attributes)::jsonb,sqlc.arg(gtin)::text)::jsonb AS result;

-- name: UpdatePublicProduct :one
SELECT catalog.update_public_product(sqlc.arg(subject)::uuid,sqlc.arg(product)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(title)::text,sqlc.arg(brand)::text)::jsonb AS result;

-- name: CreateCatalogueOffer :one
SELECT catalog.create_catalogue_offer(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(variant)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(unit)::text,sqlc.arg(price)::bigint,
 sqlc.arg(currency)::text,sqlc.arg(quantity)::integer,sqlc.arg(available)::boolean)::jsonb AS result;

-- name: CreateMeasuredOffer :one
SELECT catalog.create_measured_offer(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(variant)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(unit)::text,sqlc.arg(price)::bigint,
 sqlc.arg(currency)::text,sqlc.arg(quantity)::integer,sqlc.arg(available)::boolean,sqlc.arg(kind)::text,
 sqlc.arg(base_amount)::bigint,sqlc.arg(available_base)::bigint,sqlc.arg(rate_minor)::bigint)::jsonb AS result;

-- name: UpdateVariant :one
SELECT catalog.update_variant(sqlc.arg(subject)::uuid,sqlc.arg(variant)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(label)::text,sqlc.arg(attributes)::jsonb,sqlc.arg(gtin)::text)::jsonb AS result;

-- name: VariantStores :one
SELECT catalog.variant_stores(sqlc.arg(subject)::uuid,sqlc.arg(variant)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: ReviewCatalogue :one
SELECT catalog.review_catalogue(sqlc.arg(subject)::uuid,sqlc.arg(title)::text,sqlc.arg(brand)::text,
 sqlc.arg(label)::text,sqlc.arg(gtin)::text,sqlc.arg(excluded)::bigint)::jsonb AS result;

-- name: OperatorVariantImage :one
SELECT catalog.operator_variant_image(sqlc.arg(subject)::uuid,sqlc.arg(variant)::bigint)::jsonb AS result;

-- name: SetOperatorVariantImage :one
SELECT catalog.set_operator_variant_image(sqlc.arg(subject)::uuid,sqlc.arg(variant)::bigint,
 sqlc.arg(expected)::text,sqlc.arg(content)::bytea)::integer AS status;

-- name: PublicSmartCollection :one
SELECT catalog.public_smart_collection(
 sqlc.arg(target)::bigint,
 sqlc.arg(collection_key)::text,
 sqlc.arg(page_limit)::integer
)::jsonb AS result;

-- name: CatalogueProposalPage :one
SELECT catalog.proposal_page(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: ResolveCatalogueProposal :one
SELECT catalog.resolve_proposal(sqlc.arg(subject)::uuid,sqlc.arg(proposal_id)::bigint,
 sqlc.arg(action)::text,sqlc.arg(variant)::bigint,sqlc.arg(note)::text)::jsonb AS result;

-- name: CatalogueProposalCandidates :one
SELECT catalog.proposal_candidates(sqlc.arg(subject)::uuid,sqlc.arg(proposal_id)::bigint,
 sqlc.arg(term)::text,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: RequestCataloguePromotion :one
SELECT catalog.request_promotion_checked(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(request_id)::uuid,
 sqlc.arg(variant_id)::bigint,sqlc.arg(consent)::boolean,sqlc.arg(expected)::bigint)::jsonb AS result;

-- name: OperatorCatalogueProposalPage :one
SELECT catalog.proposal_page(sqlc.arg(subject)::uuid,NULL::bigint,sqlc.arg(after_id)::bigint,sqlc.arg(pending)::boolean)::jsonb AS result;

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

-- name: CatalogueImportJob :one
SELECT catalog.offer_import_job(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(action)::text,
 sqlc.narg(request_key)::uuid,sqlc.narg(commands)::jsonb,sqlc.narg(expected)::integer)::jsonb AS result;

-- name: ProductCategoryPage :one
SELECT catalog.product_category_page(sqlc.arg(subject)::uuid,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: ManageProductCategory :one
SELECT catalog.manage_product_category(sqlc.arg(subject)::uuid,sqlc.arg(action)::text,sqlc.arg(target)::bigint,
 sqlc.narg(request_key)::uuid,sqlc.narg(expected)::bigint,sqlc.arg(payload)::jsonb)::jsonb AS result;

-- name: AssignProductCategory :one
SELECT catalog.assign_product_category(sqlc.arg(subject)::uuid,sqlc.arg(product)::bigint,
 sqlc.arg(expected)::bigint,sqlc.narg(category)::bigint)::jsonb AS result;

-- name: SuggestProductCategories :one
SELECT catalog.suggest_product_categories(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(titles)::jsonb)::jsonb AS result;

-- name: PublicCatalogueLookup :one
SELECT catalog.public_catalogue_lookup(sqlc.arg(target_store)::bigint,sqlc.arg(items)::bigint[])::jsonb AS catalogue;

-- name: DiscoveryBarcodeOffers :one
SELECT catalog.discovery_barcode_offers(sqlc.arg(code)::text,sqlc.arg(after_id)::bigint)::jsonb AS catalogue;

-- name: DiscoverySearchOffers :one
SELECT catalog.discovery_search_offers(sqlc.arg(query)::text,sqlc.arg(page_offset)::bigint)::jsonb AS catalogue;

-- name: SearchPublicStoreCatalogue :one
SELECT catalog.search_public_store_catalogue(sqlc.arg(target_store)::bigint,sqlc.arg(query)::text)::jsonb AS catalogue;

-- name: ReadBasketComparison :one
SELECT catalog.basket_comparison(sqlc.arg(source_store)::bigint,sqlc.arg(wanted)::bigint[],
 sqlc.arg(after_store)::bigint)::jsonb AS comparison;

-- name: BasketReview :one
SELECT catalog.basket_review(sqlc.arg(source_store)::bigint,sqlc.arg(wanted)::bigint[],
 sqlc.arg(after_store)::bigint)::jsonb AS result;

-- name: PublicVariableOffers :one
SELECT catalog.public_variable_offers(sqlc.arg(target_store)::bigint,sqlc.arg(after_id)::bigint,
 sqlc.narg(code)::text,sqlc.narg(query)::text)::jsonb AS result;

-- name: OwnerVariableOffers :one
SELECT catalog.owner_variable_offers(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: DiscoveryVariableBarcodeOffers :one
SELECT catalog.discovery_variable_barcode_offers(sqlc.arg(code)::text,sqlc.arg(after_id)::bigint)::jsonb AS result;

-- name: CreateVariableOffer :one
SELECT catalog.create_variable_sale_offer(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(variant)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(kind)::text,sqlc.arg(rate)::bigint,
 sqlc.arg(currency)::text,sqlc.arg(available_base)::integer,sqlc.arg(available)::boolean)::jsonb AS result;

-- name: UpdateVariableOffer :one
SELECT catalog.update_variable_sale_offer(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_item)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(expected)::bigint,
 sqlc.arg(kind)::text,sqlc.arg(rate)::bigint,sqlc.arg(currency)::text,sqlc.arg(available)::boolean)::jsonb AS result;

-- name: PublicProductCategories :one
SELECT catalog.public_product_categories(sqlc.arg(after_id)::bigint)::jsonb AS categories;

-- name: DiscoveryCategoryOffers :one
SELECT catalog.discovery_category_offers(sqlc.arg(category_id)::bigint,sqlc.arg(page_offset)::bigint)::jsonb AS catalogue;

-- name: SubmitProductCategoryRequest :one
SELECT catalog.submit_category_request(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(request_id)::uuid,
 sqlc.arg(name_ar)::text,sqlc.narg(parent_id)::bigint)::jsonb AS result;
-- name: ProductCategoryRequestPage :one
SELECT catalog.category_request_page(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS result;
-- name: ResolveProductCategoryRequest :one
SELECT catalog.resolve_category_request(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,
 sqlc.arg(decision)::text,sqlc.narg(category_id)::bigint,sqlc.arg(note)::text)::jsonb AS result;

-- name: PublicRelatedCatalogue :one
SELECT catalog.public_related_catalogue(sqlc.arg(target_store)::bigint,
 sqlc.arg(anchor_id)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS catalogue;

-- name: PublicOfferOptionIDs :one
SELECT catalog.public_offer_option_ids(sqlc.arg(target_store)::bigint,sqlc.arg(items)::bigint[])::bigint[] AS items;

-- name: PrivateVariantImage :one
SELECT catalog.private_variant_image(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(variant)::bigint)::jsonb AS result;
-- name: SetPrivateVariantImage :one
SELECT catalog.set_private_variant_image(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(variant)::bigint,
 sqlc.arg(expected)::text,sqlc.arg(content)::bytea,sqlc.arg(rights)::text,sqlc.arg(confirmed)::boolean)::integer AS status;

-- name: PrivateItemImage :one
SELECT catalog.private_item_image(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(item)::bigint)::jsonb AS result;
-- name: SetPrivateItemImage :one
SELECT catalog.set_private_item_image(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(item)::bigint,
 sqlc.arg(expected)::text,sqlc.arg(content)::bytea,sqlc.arg(rights)::text,sqlc.arg(confirmed)::boolean)::integer AS status;

-- name: ProductReportQueue :one
SELECT catalog.product_report_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReviewProductReport :one
SELECT catalog.review_product_report(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(version)::text,sqlc.arg(decision)::text,sqlc.arg(reason)::text)::jsonb AS result;

-- name: OwnerOfferAllergens :one
SELECT catalog.owner_offer_allergens(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target)::bigint)::jsonb AS result;
-- name: SaveOfferAllergens :one
SELECT catalog.save_offer_allergens(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(expected)::bigint,sqlc.arg(version)::text,sqlc.narg(declaration)::jsonb)::jsonb AS result;
-- name: PublicOfferAllergens :one
SELECT catalog.public_offer_allergens(sqlc.arg(target_store)::bigint,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: OwnerBarcodeLabel :one
SELECT catalog.owner_barcode_label(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target_item)::bigint)::jsonb AS result;

-- name: GetOfferPurchaseLimit :one
SELECT store_id,id,revision,purchase_limit,unit FROM catalog.owner_offer_purchase_limits
WHERE provider_subject=sqlc.arg(subject)::uuid AND store_id=sqlc.arg(store_id)::bigint AND id=sqlc.arg(item_id)::bigint;

-- name: SetOfferPurchaseLimit :one
SELECT catalog.set_offer_purchase_limit(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(item_id)::bigint,sqlc.arg(expected)::bigint,sqlc.narg(maximum)::integer)::bigint AS revision;

-- name: GetOfferHours :one
SELECT store_id,id,revision,ordering_hours FROM catalog.owner_offer_hours
WHERE provider_subject=sqlc.arg(subject)::uuid AND store_id=sqlc.arg(store_id)::bigint AND id=sqlc.arg(item_id)::bigint;

-- name: SetOfferHours :one
SELECT catalog.set_offer_hours(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(item_id)::bigint,sqlc.arg(expected)::bigint,sqlc.narg(hours)::jsonb)::bigint AS revision;

-- name: OwnerOfferComplements :one
SELECT catalog.owner_offer_complements(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target)::bigint,sqlc.arg(after_id)::bigint)::jsonb AS result;
-- name: SetOfferComplements :one
SELECT catalog.set_offer_complements(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,sqlc.arg(choices)::bigint[])::bigint AS revision;
-- name: PublicOfferComplements :one
SELECT catalog.public_offer_complements(sqlc.arg(target_store)::bigint,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: OwnerOfferPreparationNote :one
SELECT catalog.owner_offer_preparation_note(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target)::bigint)::jsonb AS result;
-- name: SaveOfferPreparationNote :one
SELECT catalog.save_offer_preparation_note(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,sqlc.arg(target)::bigint,
 sqlc.arg(key)::uuid,sqlc.arg(expected)::bigint,sqlc.arg(version)::text,sqlc.arg(enabled)::boolean)::jsonb AS result;

-- name: PublicOfferComparison :one
SELECT catalog.public_offer_comparison(sqlc.arg(target_store)::bigint,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: SubmitCatalogueProposalContent :one
SELECT catalog.submit_proposal_content(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(request_id)::uuid,
 sqlc.arg(scope)::text,sqlc.arg(title)::text,sqlc.arg(brand)::text,sqlc.arg(label)::text,
 sqlc.arg(attributes)::jsonb,sqlc.arg(gtin)::text,sqlc.arg(category_id)::bigint,sqlc.arg(content)::jsonb)::jsonb AS result;

-- name: UpdateProductContent :one
SELECT catalog.update_product_content(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,sqlc.arg(product)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(content)::jsonb)::jsonb AS result;
