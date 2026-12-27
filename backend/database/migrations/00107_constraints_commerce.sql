-- +goose Up
ALTER TABLE ONLY catalog.bundle_publication_commands
    ADD CONSTRAINT bundle_publication_commands_pkey PRIMARY KEY (store_id, request_id);

ALTER TABLE ONLY catalog.bundle_publications
    ADD CONSTRAINT bundle_publications_pkey PRIMARY KEY (recipe_id);

ALTER TABLE ONLY catalog.bundle_recipe_components
    ADD CONSTRAINT bundle_recipe_components_pkey PRIMARY KEY (recipe_id, item_id);

ALTER TABLE ONLY catalog.bundle_recipes
    ADD CONSTRAINT bundle_recipes_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.bundle_recipes
    ADD CONSTRAINT bundle_recipes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.bundle_recipes
    ADD CONSTRAINT bundle_recipes_store_id_request_id_key UNIQUE (store_id, request_id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_store_id_request_id_key UNIQUE (store_id, request_id);

ALTER TABLE ONLY catalog.offer_import_jobs
    ADD CONSTRAINT offer_import_jobs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.private_offer_intents
    ADD CONSTRAINT private_offer_intents_pkey PRIMARY KEY (offer_id);

ALTER TABLE ONLY catalog.private_sku_image_events
    ADD CONSTRAINT private_sku_image_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.product_categories
    ADD CONSTRAINT product_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.product_category_creations
    ADD CONSTRAINT product_category_creations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY catalog.product_category_events
    ADD CONSTRAINT product_category_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_store_id_request_id_key UNIQUE (store_id, request_id);

ALTER TABLE ONLY catalog.product_category_terms
    ADD CONSTRAINT product_category_terms_pkey PRIMARY KEY (term);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.shared_catalogue_events
    ADD CONSTRAINT shared_catalogue_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.shared_catalogue_offer_intents
    ADD CONSTRAINT shared_catalogue_offer_intents_pkey PRIMARY KEY (offer_id);

ALTER TABLE ONLY catalog.shared_offer_intents
    ADD CONSTRAINT shared_offer_intents_pkey PRIMARY KEY (offer_id);

ALTER TABLE ONLY catalog.shared_product_creations
    ADD CONSTRAINT shared_product_creations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY catalog.shared_products
    ADD CONSTRAINT shared_products_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.shared_variant_images
    ADD CONSTRAINT shared_variant_images_pkey PRIMARY KEY (variant_id);

ALTER TABLE ONLY catalog.shared_variants
    ADD CONSTRAINT shared_variants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.shared_variants
    ADD CONSTRAINT shared_variants_product_id_label_key UNIQUE (product_id, label);

ALTER TABLE ONLY catalog.sku_gtins
    ADD CONSTRAINT sku_gtins_pkey PRIMARY KEY (sku_id);

ALTER TABLE ONLY catalog.sku_gtins
    ADD CONSTRAINT sku_gtins_store_id_gtin_key UNIQUE (store_id, gtin);

ALTER TABLE ONLY catalog.sku_images
    ADD CONSTRAINT sku_images_pkey PRIMARY KEY (sku_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_recipe_scope UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_stock_snapshot UNIQUE (id, stock_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_items_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_items_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT store_shared_variant UNIQUE (store_id, shared_variant_id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_variant_id_key UNIQUE (variant_id);

ALTER TABLE ONLY catalog.variable_offer_terms
    ADD CONSTRAINT variable_offer_terms_pkey PRIMARY KEY (item_id);

ALTER TABLE ONLY catalog.variable_offer_update_receipts
    ADD CONSTRAINT variable_offer_update_receipts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_product_id_key UNIQUE (product_id);

ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.cash_order_confirmations
    ADD CONSTRAINT cash_order_confirmations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_id_customer_person_id_key UNIQUE (id, customer_person_id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.measured_return_receipts
    ADD CONSTRAINT measured_return_receipts_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_measured_quantities
    ADD CONSTRAINT order_measured_quantities_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_message_audio
    ADD CONSTRAINT order_message_audio_pkey PRIMARY KEY (message_id);

ALTER TABLE ONLY commerce.order_message_documents
    ADD CONSTRAINT order_message_documents_pkey PRIMARY KEY (message_id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_pkey PRIMARY KEY (order_id, reader_id, reader_role);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_order_id_sender_id_sender_role_request_id_key UNIQUE (order_id, sender_id, sender_role, request_id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.order_pack_measurements
    ADD CONSTRAINT order_pack_measurements_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_pickup_locations
    ADD CONSTRAINT order_pickup_locations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.order_saved_addresses
    ADD CONSTRAINT order_saved_addresses_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_sequence_id_key UNIQUE (sequence_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.count_approvals
    ADD CONSTRAINT count_approvals_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_pkey PRIMARY KEY (order_id, expected_revision);

ALTER TABLE ONLY inventory.fixed_sale_packs
    ADD CONSTRAINT fixed_sale_packs_pkey PRIMARY KEY (stock_id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_pkey PRIMARY KEY (batch_id, order_id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_order_id_reference_key UNIQUE (order_id, reference);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.reservation_lot_allocations
    ADD CONSTRAINT reservation_lot_allocations_pkey PRIMARY KEY (order_id, stock_id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_pkey PRIMARY KEY (order_id, stock_id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_pkey PRIMARY KEY (shipment_id, lot_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_id_catalog_stock_id_key UNIQUE (id, catalog_stock_id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_id_key UNIQUE (id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_pkey PRIMARY KEY (stock_id, lot_id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_root_stock_id_code_unit_key UNIQUE (root_stock_id, code, unit);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_offer_basis UNIQUE (id, sku_id, unit);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_parent_stock_id_branch_id_key UNIQUE (parent_stock_id, branch_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_stock_id_reference_key UNIQUE (stock_id, reference);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_stock_id_reference_key UNIQUE (stock_id, reference);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.variable_sale_units
    ADD CONSTRAINT variable_sale_units_pkey PRIMARY KEY (stock_id);

ALTER TABLE ONLY merchants.discovery_categories
    ADD CONSTRAINT discovery_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.discovery_category_creations
    ADD CONSTRAINT discovery_category_creations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY merchants.discovery_category_events
    ADD CONSTRAINT discovery_category_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchant_person_identity UNIQUE (id, person_id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchants_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.store_appearance
    ADD CONSTRAINT store_appearance_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_appearance_publications
    ADD CONSTRAINT store_appearance_publications_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_availability
    ADD CONSTRAINT store_availability_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_branches
    ADD CONSTRAINT store_branches_pkey PRIMARY KEY (store_id, id);

ALTER TABLE ONLY merchants.store_discovery_locations
    ADD CONSTRAINT store_discovery_locations_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY merchants.store_media_assets
    ADD CONSTRAINT store_media_assets_pkey PRIMARY KEY (store_id, kind, digest);

ALTER TABLE ONLY merchants.store_media_attestations
    ADD CONSTRAINT store_media_attestations_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_media
    ADD CONSTRAINT store_media_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_media_publications
    ADD CONSTRAINT store_media_publications_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_owners
    ADD CONSTRAINT store_owners_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_schedule_closures
    ADD CONSTRAINT store_schedule_closures_pkey PRIMARY KEY (store_id, local_date);

ALTER TABLE ONLY merchants.store_service_areas
    ADD CONSTRAINT store_service_areas_pkey PRIMARY KEY (store_id, service_area_id);

ALTER TABLE ONLY merchants.stores
    ADD CONSTRAINT stores_pkey PRIMARY KEY (id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_coupon_id_key UNIQUE (coupon_id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_pkey PRIMARY KEY (id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_pkey PRIMARY KEY (id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_store_id_code_key UNIQUE (store_id, code);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, capability);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_command_id_key UNIQUE (command_id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_pkey PRIMARY KEY (attempt_id, status);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_request_id_revision_key UNIQUE (request_id, revision);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT shopping_attempt_request_id UNIQUE (request_id, id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT shopping_request_creation_key UNIQUE (customer_person_id, creation_key);

ALTER TABLE ONLY shopping.site_publishers
    ADD CONSTRAINT site_publishers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_pkey PRIMARY KEY (site_id, revision);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_creation_key_key UNIQUE (creation_key);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_domain_key UNIQUE (domain);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_pkey PRIMARY KEY (id);

CREATE UNIQUE INDEX catalogue_gtin_scope ON catalog.shared_variants USING btree (COALESCE(scope_store_id, (0)::bigint), gtin) WHERE (gtin IS NOT NULL);

CREATE UNIQUE INDEX catalogue_pending_gtin ON catalog.catalogue_proposals USING btree (store_id, scope, gtin) WHERE ((state = 'pending'::text) AND (gtin <> ''::text));

CREATE UNIQUE INDEX catalogue_pending_name ON catalog.catalogue_proposals USING btree (store_id, scope, lower(title), lower(brand), lower(label)) WHERE (state = 'pending'::text);

CREATE UNIQUE INDEX catalogue_product_name_scope ON catalog.shared_products USING btree (COALESCE(scope_store_id, (0)::bigint), lower(title), lower(brand));

CREATE UNIQUE INDEX offer_import_one_open ON catalog.offer_import_jobs USING btree (store_id) WHERE (closed_at IS NULL);

CREATE UNIQUE INDEX pending_product_category_request ON catalog.product_category_requests USING btree (store_id, catalog.category_term(name_ar), COALESCE(parent_id, (0)::bigint)) WHERE (state = 'pending'::text);

CREATE INDEX product_categories_parent_order ON catalog.product_categories USING btree (parent_id, sort_order, id);

CREATE INDEX product_category_terms_category ON catalog.product_category_terms USING btree (category_id);

CREATE INDEX store_items_stock_id_idx ON catalog.store_items USING btree (stock_id, id);

CREATE INDEX store_items_store_id_idx ON catalog.store_items USING btree (store_id, id);

CREATE INDEX after_delivery_pending_orders_idx ON commerce.after_delivery_reviews USING btree (order_id) WHERE (acknowledged_at IS NULL);

CREATE UNIQUE INDEX checkout_attempt_one_active_per_store ON commerce.checkout_attempts USING btree (customer_person_id, ((reviewed_body ->> 'storeId'::text))) WHERE (NOT closed);

CREATE INDEX checkout_attempts_journey ON commerce.checkout_attempts USING btree (journey_id) WHERE (journey_id IS NOT NULL);

CREATE INDEX checkout_journeys_owner_latest ON commerce.checkout_journeys USING btree (customer_person_id, created_at DESC, id DESC);

CREATE INDEX operator_orders_status_id_idx ON commerce.orders USING btree (status, id DESC);

CREATE INDEX order_messages_page_idx ON commerce.order_messages USING btree (order_id, id DESC);

CREATE INDEX orders_completed_marketing_customer_idx ON commerce.orders USING btree (customer_person_id, store_id, created_at, id) WHERE (status = 'completed'::text);

CREATE INDEX orders_completed_marketing_period_idx ON commerce.orders USING btree (created_at, store_id, id) WHERE (status = 'completed'::text);

CREATE INDEX orders_customer_idx ON commerce.orders USING btree (customer_person_id, id);

CREATE INDEX orders_store_idx ON commerce.orders USING btree (store_id, id);

CREATE INDEX return_inspection_pending_orders_idx ON commerce.return_inspections USING btree (order_id) WHERE (inspected_at IS NULL);

CREATE INDEX return_inspections_review_order ON commerce.return_inspections USING btree (inspected_at DESC, order_id DESC, item_id DESC) WHERE (inspected_at IS NOT NULL);

CREATE INDEX branch_transfer_source_idx ON inventory.branch_transfers USING btree (stock_id, sequence_id DESC);

CREATE UNIQUE INDEX count_approvals_stock_basis ON inventory.count_approvals USING btree (((command ->> 'stock'::text)), (((command ->> 'expected'::text))::bigint) DESC);

CREATE INDEX inventory_movements_stock_idx ON inventory.movements USING btree (stock_id, id);

CREATE UNIQUE INDEX inventory_one_assembly_effect ON inventory.movements USING btree (assembly_id, stock_id) WHERE (assembly_id IS NOT NULL);

CREATE UNIQUE INDEX inventory_one_opening ON inventory.movements USING btree (stock_id) WHERE (kind = 'opening'::text);

CREATE UNIQUE INDEX inventory_one_order_effect ON inventory.movements USING btree (order_id, stock_id, kind) WHERE (order_id IS NOT NULL);

CREATE INDEX inventory_replenishment_movements ON inventory.movements USING btree (stock_id, kind, recorded_at) WHERE (kind = ANY (ARRAY['opening'::text, 'unit_recount'::text, 'consume'::text]));

CREATE INDEX inventory_replenishment_purchases ON inventory.purchase_orders USING btree (store_id, stock_id);

CREATE INDEX inventory_reservation_held_stock_idx ON inventory.reservations USING btree (stock_id) WHERE (state = 'held'::text);

CREATE INDEX inventory_reservations_recent_idx ON inventory.reservations USING btree (stock_id, recorded_at DESC, order_id DESC);

CREATE INDEX purchase_batches_store_page ON inventory.purchase_batches USING btree (store_id, created_at DESC, id DESC);

CREATE INDEX purchase_delivery_rejections_page ON inventory.purchase_delivery_rejections USING btree (order_id, recorded_at DESC, request_id DESC);

CREATE INDEX purchase_lot_store_code ON inventory.purchase_receipt_lots USING btree (store_id, lot_code, receipt_id);

CREATE INDEX purchase_order_receipts_order ON inventory.purchase_order_receipts USING btree (order_id);

CREATE INDEX purchase_orders_offer ON inventory.purchase_orders USING btree (store_id, offer_id, created_at DESC, id);

CREATE INDEX purchase_receipt_lots_identity ON inventory.purchase_receipt_lots USING btree (store_id, stock_id, lot_code);

CREATE UNIQUE INDEX stock_receipt_one_movement ON inventory.movements USING btree (receipt_id) WHERE (receipt_id IS NOT NULL);

CREATE INDEX stock_shipment_event_page ON inventory.stock_shipment_events USING btree (shipment_id, recorded_at DESC, request_id DESC);

CREATE UNIQUE INDEX stock_shipment_one_movement ON inventory.movements USING btree (shipment_event_id) WHERE (shipment_event_id IS NOT NULL);

CREATE INDEX stock_shipment_page ON inventory.stock_shipments USING btree (store_id, offer_id, created_at DESC, id DESC);

CREATE UNIQUE INDEX stock_transfer_one_movement_per_side ON inventory.movements USING btree (transfer_id, kind) WHERE (transfer_id IS NOT NULL);

CREATE UNIQUE INDEX stock_unlocated_sku ON inventory.stock USING btree (sku_id) WHERE (branch_id IS NULL);

CREATE UNIQUE INDEX supplier_store_name ON inventory.suppliers USING btree (store_id, lower(name));

CREATE INDEX supplier_store_page ON inventory.suppliers USING btree (store_id, id);

CREATE UNIQUE INDEX discovery_category_name ON merchants.discovery_categories USING btree (lower(name_ar));

CREATE UNIQUE INDEX store_branch_site ON merchants.store_branches USING btree (store_id, service_area_id, lower(address));

CREATE INDEX store_service_areas_area_idx ON merchants.store_service_areas USING btree (service_area_id, store_id);

CREATE INDEX campaigns_store_idx ON promotions.campaigns USING btree (store_id, id DESC);

CREATE INDEX coupons_store_idx ON promotions.coupons USING btree (store_id, id DESC);

CREATE INDEX order_redemptions_coupon_idx ON promotions.order_redemptions USING btree (coupon_id, redeemed_at DESC);

CREATE INDEX shopping_requests_customer_idx ON shopping.requests USING btree (customer_person_id, id DESC);

CREATE INDEX shopping_requests_state_idx ON shopping.requests USING btree (state, id DESC);
