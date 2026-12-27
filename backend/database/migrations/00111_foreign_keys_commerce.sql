-- +goose Up
ALTER TABLE ONLY catalog.bundle_publication_commands
    ADD CONSTRAINT bundle_publication_commands_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY catalog.bundle_publications
    ADD CONSTRAINT bundle_publications_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY catalog.bundle_recipe_components
    ADD CONSTRAINT bundle_recipe_components_item_id_store_id_fkey FOREIGN KEY (item_id, store_id) REFERENCES catalog.store_items(id, store_id);

ALTER TABLE ONLY catalog.bundle_recipe_components
    ADD CONSTRAINT bundle_recipe_components_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY catalog.bundle_recipes
    ADD CONSTRAINT bundle_recipes_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_promotion_product_id_fkey FOREIGN KEY (promotion_product_id) REFERENCES catalog.shared_products(id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_variant_id_fkey FOREIGN KEY (variant_id) REFERENCES catalog.shared_variants(id);

ALTER TABLE ONLY catalog.offer_import_jobs
    ADD CONSTRAINT offer_import_jobs_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.private_offer_intents
    ADD CONSTRAINT private_offer_intents_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.private_sku_image_events
    ADD CONSTRAINT private_sku_image_events_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.private_sku_image_events
    ADD CONSTRAINT private_sku_image_events_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.product_categories
    ADD CONSTRAINT product_categories_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.product_category_events
    ADD CONSTRAINT product_category_events_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.product_category_terms
    ADD CONSTRAINT product_category_terms_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_shared_variant_id_fkey FOREIGN KEY (shared_variant_id) REFERENCES catalog.shared_variants(id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY catalog.shared_catalogue_events
    ADD CONSTRAINT shared_catalogue_events_product_id_fkey FOREIGN KEY (product_id) REFERENCES catalog.shared_products(id);

ALTER TABLE ONLY catalog.shared_catalogue_offer_intents
    ADD CONSTRAINT shared_catalogue_offer_intents_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.shared_catalogue_offer_intents
    ADD CONSTRAINT shared_catalogue_offer_intents_variant_id_fkey FOREIGN KEY (variant_id) REFERENCES catalog.shared_variants(id);

ALTER TABLE ONLY catalog.shared_offer_intents
    ADD CONSTRAINT shared_offer_intents_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.shared_offer_intents
    ADD CONSTRAINT shared_offer_intents_source_item_id_fkey FOREIGN KEY (source_item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.shared_products
    ADD CONSTRAINT shared_products_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.shared_products
    ADD CONSTRAINT shared_products_scope_store_id_fkey FOREIGN KEY (scope_store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.shared_variant_images
    ADD CONSTRAINT shared_variant_images_variant_id_fkey FOREIGN KEY (variant_id) REFERENCES catalog.shared_variants(id);

ALTER TABLE ONLY catalog.shared_variants
    ADD CONSTRAINT shared_variants_product_id_fkey FOREIGN KEY (product_id) REFERENCES catalog.shared_products(id);

ALTER TABLE ONLY catalog.shared_variants
    ADD CONSTRAINT shared_variants_scope_store_id_fkey FOREIGN KEY (scope_store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.sku_gtins
    ADD CONSTRAINT sku_gtins_sku_id_store_id_fkey FOREIGN KEY (sku_id, store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY catalog.sku_images
    ADD CONSTRAINT sku_images_sku_id_store_id_fkey FOREIGN KEY (sku_id, store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_sku_scope FOREIGN KEY (sku_id, store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_stock_basis FOREIGN KEY (stock_id, sku_id, unit) REFERENCES inventory.stock(id, sku_id, unit) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_items_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_variant_id_store_id_fkey FOREIGN KEY (variant_id, store_id) REFERENCES catalog.variants(id, store_id);

ALTER TABLE ONLY catalog.variable_offer_terms
    ADD CONSTRAINT variable_offer_terms_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.variable_offer_update_receipts
    ADD CONSTRAINT variable_offer_update_receipts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY catalog.variable_offer_update_receipts
    ADD CONSTRAINT variable_offer_update_receipts_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_product_id_store_id_fkey FOREIGN KEY (product_id, store_id) REFERENCES catalog.products(id, store_id);

ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_acknowledged_by_fkey FOREIGN KEY (acknowledged_by) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.cash_order_confirmations
    ADD CONSTRAINT cash_order_confirmations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempt_parent_owner FOREIGN KEY (journey_id, customer_person_id) REFERENCES commerce.checkout_journeys(id, customer_person_id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempts_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.measured_return_receipts
    ADD CONSTRAINT measured_return_receipts_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_measured_quantities(order_id, item_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_item_id_catalog_stock_id_fkey FOREIGN KEY (item_id, catalog_stock_id) REFERENCES catalog.store_items(id, stock_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_stock_id_catalog_stock_id_fkey FOREIGN KEY (stock_id, catalog_stock_id) REFERENCES inventory.stock(id, catalog_stock_id);

ALTER TABLE ONLY commerce.order_measured_quantities
    ADD CONSTRAINT order_measured_quantities_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.order_message_audio
    ADD CONSTRAINT order_message_audio_message_id_fkey FOREIGN KEY (message_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_message_documents
    ADD CONSTRAINT order_message_documents_message_id_fkey FOREIGN KEY (message_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_reader_id_fkey FOREIGN KEY (reader_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_through_id_fkey FOREIGN KEY (through_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.order_pack_measurements
    ADD CONSTRAINT order_pack_measurements_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.order_pickup_locations
    ADD CONSTRAINT order_pickup_locations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_saved_addresses
    ADD CONSTRAINT order_saved_addresses_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_delivery_service_area_id_fkey FOREIGN KEY (delivery_service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_inspected_by_fkey FOREIGN KEY (inspected_by) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.after_delivery_reviews(order_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_received_by_fkey FOREIGN KEY (received_by) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_branch_stock_id_fkey FOREIGN KEY (branch_stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_output_item_id_store_id_fkey FOREIGN KEY (output_item_id, store_id) REFERENCES catalog.store_items(id, store_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.count_approvals
    ADD CONSTRAINT count_approvals_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY inventory.fixed_sale_packs
    ADD CONSTRAINT fixed_sale_packs_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_assembly_id_fkey FOREIGN KEY (assembly_id) REFERENCES inventory.bundle_assemblies(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_order_id_stock_id_fkey FOREIGN KEY (order_id, stock_id) REFERENCES inventory.reservations(order_id, stock_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_shipment_event_id_fkey FOREIGN KEY (shipment_event_id) REFERENCES inventory.stock_shipment_events(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_transfer_id_fkey FOREIGN KEY (transfer_id) REFERENCES inventory.branch_transfers(request_id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_batch_id_fkey FOREIGN KEY (batch_id) REFERENCES inventory.purchase_batches(id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES inventory.suppliers(id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES inventory.suppliers(id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.purchase_order_receipts(receipt_id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.reservation_lot_allocations
    ADD CONSTRAINT reservation_lot_allocations_order_id_stock_id_fkey FOREIGN KEY (order_id, stock_id) REFERENCES inventory.reservations(order_id, stock_id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES inventory.stock_shipments(id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_branch_store_id_branch_id_fkey FOREIGN KEY (branch_store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_root_stock_id_fkey FOREIGN KEY (root_stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_parent_stock_id_sku_id_unit_fkey FOREIGN KEY (parent_stock_id, sku_id, unit) REFERENCES inventory.stock(id, sku_id, unit);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES inventory.stock_shipments(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_sku_id_branch_store_id_fkey FOREIGN KEY (sku_id, branch_store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_sku_scope FOREIGN KEY (sku_id) REFERENCES catalog.store_skus(id);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.variable_sale_units
    ADD CONSTRAINT variable_sale_units_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY merchants.store_appearance
    ADD CONSTRAINT appearance_publication_fk FOREIGN KEY (store_id, published_revision) REFERENCES merchants.store_appearance_publications(store_id, revision);

ALTER TABLE ONLY merchants.discovery_category_events
    ADD CONSTRAINT discovery_category_events_category_id_fkey FOREIGN KEY (category_id) REFERENCES merchants.discovery_categories(id);

ALTER TABLE ONLY merchants.discovery_category_events
    ADD CONSTRAINT discovery_category_events_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY merchants.store_appearance_publications
    ADD CONSTRAINT store_appearance_publications_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY merchants.store_appearance_publications
    ADD CONSTRAINT store_appearance_publications_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_appearance(store_id);

ALTER TABLE ONLY merchants.store_appearance
    ADD CONSTRAINT store_appearance_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_availability
    ADD CONSTRAINT store_availability_platform_city_id_fkey FOREIGN KEY (platform_city_id) REFERENCES geography.cities(id);

ALTER TABLE ONLY merchants.store_availability
    ADD CONSTRAINT store_availability_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id) ON DELETE CASCADE;

ALTER TABLE ONLY merchants.store_branches
    ADD CONSTRAINT store_branches_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY merchants.store_branches
    ADD CONSTRAINT store_branches_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_discovery_locations
    ADD CONSTRAINT store_discovery_locations_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_category_id_fkey FOREIGN KEY (category_id) REFERENCES merchants.discovery_categories(id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_media_assets
    ADD CONSTRAINT store_media_assets_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_media_attestations
    ADD CONSTRAINT store_media_attestations_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY merchants.store_media_attestations
    ADD CONSTRAINT store_media_attestations_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_media_publications
    ADD CONSTRAINT store_media_publications_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY merchants.store_media_publications
    ADD CONSTRAINT store_media_publications_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_media(store_id);

ALTER TABLE ONLY merchants.store_media
    ADD CONSTRAINT store_media_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_media
    ADD CONSTRAINT store_media_store_id_published_revision_fkey FOREIGN KEY (store_id, published_revision) REFERENCES merchants.store_media_publications(store_id, revision);

ALTER TABLE ONLY merchants.store_owners
    ADD CONSTRAINT store_owners_merchant_id_fkey FOREIGN KEY (merchant_id) REFERENCES merchants.merchants(id);

ALTER TABLE ONLY merchants.store_owners
    ADD CONSTRAINT store_owners_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY merchants.store_schedule_closures
    ADD CONSTRAINT store_schedule_closures_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_availability(store_id) ON DELETE CASCADE;

ALTER TABLE ONLY merchants.store_service_areas
    ADD CONSTRAINT store_service_areas_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY merchants.store_service_areas
    ADD CONSTRAINT store_service_areas_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_availability(store_id) ON DELETE CASCADE;

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES promotions.coupons(id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES promotions.coupons(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_city_id_fkey FOREIGN KEY (city_id) REFERENCES geography.cities(id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_received_by_fkey FOREIGN KEY (received_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_hub_receipt_id_fkey FOREIGN KEY (hub_receipt_id) REFERENCES shopping.hub_receipts(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_purchase_attempt_id_fkey FOREIGN KEY (purchase_attempt_id) REFERENCES shopping.purchase_attempts(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_attempt_id_fkey FOREIGN KEY (attempt_id) REFERENCES shopping.purchase_attempts(id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_destination_request_id_fkey FOREIGN KEY (destination_request_id) REFERENCES shopping.delivery_destinations(request_id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_site_id_fkey FOREIGN KEY (site_id) REFERENCES shopping.sites(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT shopping_purchase_quote FOREIGN KEY (request_id, quote_revision) REFERENCES shopping.quotes(request_id, revision);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT shopping_receipt_attempt FOREIGN KEY (request_id, purchase_attempt_id) REFERENCES shopping.purchase_attempts(request_id, id);

ALTER TABLE ONLY shopping.site_publishers
    ADD CONSTRAINT site_publishers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_publisher_id_fkey FOREIGN KEY (publisher_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_site_id_fkey FOREIGN KEY (site_id) REFERENCES shopping.sites(id);
