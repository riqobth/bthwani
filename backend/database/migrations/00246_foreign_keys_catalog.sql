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
