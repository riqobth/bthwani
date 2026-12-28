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



ALTER TABLE ONLY catalog.catalogue_events
    ADD CONSTRAINT catalogue_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.offer_creation_receipts
    ADD CONSTRAINT offer_creation_receipts_pkey PRIMARY KEY (offer_id);


ALTER TABLE ONLY catalog.product_creation_receipts
    ADD CONSTRAINT product_creation_receipts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.variant_images
    ADD CONSTRAINT variant_images_pkey PRIMARY KEY (variant_id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_product_id_label_key UNIQUE (product_id, label);




ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_recipe_scope UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_stock_snapshot UNIQUE (id, stock_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_items_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_items_request_id_key UNIQUE (request_id);


ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_pkey PRIMARY KEY (id);


ALTER TABLE ONLY catalog.variable_offer_terms
    ADD CONSTRAINT variable_offer_terms_pkey PRIMARY KEY (item_id);

ALTER TABLE ONLY catalog.variable_offer_update_receipts
    ADD CONSTRAINT variable_offer_update_receipts_pkey PRIMARY KEY (request_id);




CREATE UNIQUE INDEX catalogue_gtin ON catalog.variants USING btree (gtin) WHERE (gtin IS NOT NULL);

CREATE UNIQUE INDEX catalogue_pending_gtin ON catalog.catalogue_proposals USING btree (store_id, scope, gtin) WHERE ((state = 'pending'::text) AND (gtin <> ''::text));

CREATE UNIQUE INDEX catalogue_pending_name ON catalog.catalogue_proposals USING btree (store_id, scope, lower(title), lower(brand), lower(label)) WHERE (state = 'pending'::text);

CREATE UNIQUE INDEX catalogue_product_name_scope ON catalog.products USING btree (COALESCE(scope_store_id, (0)::bigint), lower(title), lower(brand));

CREATE UNIQUE INDEX offer_import_one_open ON catalog.offer_import_jobs USING btree (store_id) WHERE (closed_at IS NULL);

CREATE UNIQUE INDEX pending_product_category_request ON catalog.product_category_requests USING btree (store_id, catalog.category_term(name_ar), COALESCE(parent_id, (0)::bigint)) WHERE (state = 'pending'::text);

CREATE INDEX product_categories_parent_order ON catalog.product_categories USING btree (parent_id, sort_order, id);

CREATE INDEX product_category_terms_category ON catalog.product_category_terms USING btree (category_id);

CREATE INDEX store_items_stock_id_idx ON catalog.store_items USING btree (stock_id, id);

CREATE INDEX store_items_store_id_idx ON catalog.store_items USING btree (store_id, id);

ALTER TABLE ONLY catalog.store_skus ADD CONSTRAINT store_skus_store_variant_key UNIQUE (store_id,variant_id);

ALTER TABLE ONLY catalog.store_items ADD CONSTRAINT store_items_sku_key UNIQUE (sku_id);
ALTER TABLE ONLY catalog.store_items ADD CONSTRAINT store_items_stock_key UNIQUE (stock_id);
