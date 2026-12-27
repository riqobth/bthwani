-- +goose Up
CREATE TABLE support.messages (
    id bigint NOT NULL,
    case_id bigint NOT NULL,
    actor_id bigint NOT NULL,
    role text NOT NULL,
    request_id uuid NOT NULL,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT messages_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 1000) AND (body = btrim(body)) AND (body !~ '[[:cntrl:]]'::text))),
    CONSTRAINT messages_role_check CHECK ((role = ANY (ARRAY['customer'::text, 'operator'::text])))
);

ALTER TABLE support.messages ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME support.messages_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE support.notifications (
    id bigint NOT NULL,
    case_id bigint NOT NULL,
    customer_id bigint NOT NULL,
    kind text NOT NULL,
    message_id bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    read_at timestamp with time zone,
    CONSTRAINT notifications_check CHECK ((((kind = 'reply'::text) AND (message_id IS NOT NULL)) OR ((kind = 'resolved'::text) AND (message_id IS NULL)))),
    CONSTRAINT notifications_kind_check CHECK ((kind = ANY (ARRAY['reply'::text, 'resolved'::text])))
);

ALTER TABLE support.notifications ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME support.notifications_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

GRANT USAGE ON SCHEMA appearance TO scope_runtime;

GRANT USAGE ON SCHEMA catalog TO scope_runtime;

GRANT USAGE ON SCHEMA commerce TO scope_runtime;

GRANT USAGE ON SCHEMA content TO scope_runtime;

GRANT USAGE ON SCHEMA developer TO scope_runtime;

GRANT USAGE ON SCHEMA discovery TO scope_runtime;

GRANT USAGE ON SCHEMA finance TO scope_runtime;

GRANT USAGE ON SCHEMA fulfillment TO scope_runtime;

GRANT USAGE ON SCHEMA geography TO scope_runtime;

GRANT USAGE ON SCHEMA identity TO scope_runtime;

GRANT USAGE ON SCHEMA inventory TO scope_runtime;

GRANT USAGE ON SCHEMA logistics TO scope_runtime;

GRANT USAGE ON SCHEMA merchants TO scope_runtime;

GRANT USAGE ON SCHEMA mobility TO scope_runtime;

GRANT USAGE ON SCHEMA notifications TO scope_runtime;

GRANT USAGE ON SCHEMA operators TO scope_runtime;

GRANT USAGE ON SCHEMA promotions TO scope_runtime;

GRANT USAGE ON SCHEMA shopping TO scope_runtime;

GRANT USAGE ON SCHEMA support TO scope_runtime;

REVOKE ALL ON FUNCTION appearance.app_state(subject uuid, app_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.app_state(subject uuid, app_name text) TO scope_runtime;

REVOKE ALL ON FUNCTION appearance.change_app(subject uuid, app_name text, expected bigint, command text, v jsonb, restore bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.change_app(subject uuid, app_name text, expected bigint, command text, v jsonb, restore bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION appearance.change_personal(subject uuid, expected bigint, new_accent text) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.change_personal(subject uuid, expected bigint, new_accent text) TO scope_runtime;

REVOKE ALL ON FUNCTION appearance.default_value(app text) FROM PUBLIC;

REVOKE ALL ON FUNCTION appearance.merchant_person(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION appearance.operator_person(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION appearance.personal_state(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.personal_state(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION appearance.public_value(app_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.public_value(app_name text) TO scope_runtime;

REVOKE ALL ON FUNCTION appearance.valid_value(app text, v jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.add_shared_product_variant(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.add_shared_product_variant(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.advance_variable_offer_terms() FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.assign_product_category(subject uuid, product bigint, expected bigint, category bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.assign_product_category(subject uuid, product bigint, expected bigint, category bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.bump_stock_offer_revisions(target_stock uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.bundle_owner(subject uuid, target_store bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.bundle_publication(subject uuid, target_store bigint, recipe uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.bundle_publication(subject uuid, target_store bigint, recipe uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.bundle_recipe_json(target uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.category_json(c catalog.product_categories) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.category_request_json(r catalog.product_category_requests) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.category_request_page(subject uuid, target_store bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.category_request_page(subject uuid, target_store bigint, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.category_term(value text) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.create_categorized_shared_product(subject uuid, request_key uuid, category bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_categorized_shared_product(subject uuid, request_key uuid, category bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.create_item(subject uuid, target_store bigint, request_key uuid, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.create_measured_shared_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_measured_shared_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.create_shared_catalogue_offer_legacy(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.create_shared_offer_legacy(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.effective_item_images(target_store bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.fixed_pack_comparison(stock uuid, price bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.initialize_private_sku(target_store bigint, product_title text) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.link_shared_identity(subject uuid, target_store bigint, target_item bigint, variant bigint, expected bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.list_bundle_recipes(subject uuid, target_store bigint, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.list_bundle_recipes(subject uuid, target_store bigint, after_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.lock_category_operator(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.lock_variant_category(target_store bigint, variant bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.manage_product_category(subject uuid, action text, target bigint, request_key uuid, expected bigint, payload jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.manage_product_category(subject uuid, action text, target bigint, request_key uuid, expected bigint, payload jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.marketplace_barcode_offers(code text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_barcode_offers(code text, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.marketplace_basket_comparison(source_store bigint, wanted bigint[], after_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_basket_comparison(source_store bigint, wanted bigint[], after_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.marketplace_basket_review(source_store bigint, wanted bigint[], after_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_basket_review(source_store bigint, wanted bigint[], after_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.marketplace_category_offers(category bigint, page_offset bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_category_offers(category bigint, page_offset bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.marketplace_public_offers() FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_public_offers() TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.marketplace_search_offers(query text, page_offset bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_search_offers(query text, page_offset bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.measured_price_minor(rate_minor bigint, base_amount bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.offer_import_job(subject uuid, target_store bigint, action text, request_key uuid, commands jsonb, expected integer) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.offer_import_job(subject uuid, target_store bigint, action text, request_key uuid, commands jsonb, expected integer) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.offer_search_score(item_id bigint, title text, unit text, category jsonb, needle text, terms text[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.offer_search_text(value text) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.operator_legacy_catalogue(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.operator_legacy_catalogue(subject uuid, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.operator_link_shared_identity(subject uuid, target_store bigint, target_item bigint, variant bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.operator_link_shared_identity(subject uuid, target_store bigint, target_item bigint, variant bigint, expected bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.operator_variant_image(subject uuid, variant bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.operator_variant_image(subject uuid, variant bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.owner_image(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_image(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.owner_private_creation(subject uuid, target_store bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_private_creation(subject uuid, target_store bigint, request_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.private_item_image(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.private_item_image(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.private_variant_image(subject uuid, target_store bigint, variant bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.private_variant_image(subject uuid, target_store bigint, variant bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.product_category_page(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.product_category_page(subject uuid, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.promotion_snapshot(product bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.proposal_candidates(subject uuid, target bigint, term text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.proposal_candidates(subject uuid, target bigint, term text, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.proposal_json(target bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.proposal_page(subject uuid, target_store bigint, after_id bigint, pending_only boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.proposal_page(subject uuid, target_store bigint, after_id bigint, pending_only boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_bundle_recipe(target uuid, target_store bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.public_bundle_recipes(target_store bigint, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_bundle_recipes(target_store bigint, after_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.public_catalogue_with_pickup(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_catalogue_with_pickup(target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_central_catalogue(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_central_catalogue(target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_image_visible(target_store bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.public_item_image(target_store bigint, target_item bigint, version text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_item_image(target_store bigint, target_item bigint, version text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_item_images(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_item_images(target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_item_images_for(target_store bigint, items bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_item_images_for(target_store bigint, items bigint[]) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_offer_category(shared_variant bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[]) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_offer_search_query(query text, OUT needle text, OUT terms text[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.public_product_categories(after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_product_categories(after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.rename_private_product(target_sku uuid, target_store bigint, product_title text) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.resolve_category_request(subject uuid, target bigint, expected bigint, decision text, linked bigint, note_value text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.resolve_category_request(subject uuid, target bigint, expected bigint, decision text, linked bigint, note_value text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.review_shared_catalogue(subject uuid, term_title text, term_brand text, term_label text, term_code text, excluded bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.review_shared_catalogue(subject uuid, term_title text, term_brand text, term_label text, term_code text, excluded bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.save_bundle_recipe_legacy(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.save_shared_product(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.search_public_store_catalogue(target bigint, include_pickup boolean, query text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.search_public_store_catalogue(target bigint, include_pickup boolean, query text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.set_bundle_publication(subject uuid, target_store bigint, recipe uuid, request_key uuid, expected integer, desired boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_bundle_publication(subject uuid, target_store bigint, recipe uuid, request_key uuid, expected integer, desired boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.set_operator_variant_image(subject uuid, variant bigint, expected text, content_value bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_operator_variant_image(subject uuid, variant bigint, expected text, content_value bytea) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.set_owner_gtin(subject uuid, target_store bigint, target_item bigint, expected text, next_code text) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.set_owner_image(subject uuid, target_store bigint, target_item bigint, expected text, content_value bytea) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.set_private_item_image(subject uuid, target_store bigint, target_item bigint, expected text, content_value bytea, rights text, confirmed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_private_item_image(subject uuid, target_store bigint, target_item bigint, expected text, content_value bytea, rights text, confirmed boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.set_private_variant_image(subject uuid, target_store bigint, variant bigint, expected text, content_value bytea, rights text, confirmed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_private_variant_image(subject uuid, target_store bigint, variant bigint, expected text, content_value bytea, rights text, confirmed boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.set_variant_scope() FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.shared_catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.shared_catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.shared_operator(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.shared_store_access(subject uuid, target bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.shared_variant_json(target bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.shared_variant_stores(subject uuid, target bigint, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.shared_variant_stores(subject uuid, target bigint, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.submit_categorized_proposal(subject uuid, target_store bigint, request_key uuid, scope_value text, title_value text, brand_value text, label_value text, attrs jsonb, code text, category bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.submit_categorized_proposal(subject uuid, target_store bigint, request_key uuid, scope_value text, title_value text, brand_value text, label_value text, attrs jsonb, code text, category bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.submit_category_request(subject uuid, target_store bigint, request_key uuid, requested_name text, parent bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.submit_category_request(subject uuid, target_store bigint, request_key uuid, requested_name text, parent bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.submit_proposal(subject uuid, target_store bigint, request_key uuid, scope_value text, title_value text, brand_value text, label_value text, attrs jsonb, code text) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.suggest_product_categories(subject uuid, target_store bigint, titles jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.suggest_product_categories(subject uuid, target_store bigint, titles jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.update_item_legacy(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.update_shared_product(subject uuid, target bigint, expected bigint, new_title text, new_brand text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_shared_product(subject uuid, target bigint, expected bigint, new_title text, new_brand text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.update_shared_variant(subject uuid, target bigint, expected bigint, new_label text, attrs jsonb, code text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_shared_variant(subject uuid, target bigint, expected bigint, new_label text, attrs jsonb, code text) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION catalog.valid_gtin(code text) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.valid_import_fixed_pack(input jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.valid_offer_import_base_commands(commands jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION catalog.valid_offer_import_commands(commands jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.ack_after_delivery_review(subject uuid, target_store bigint, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.ack_after_delivery_review(subject uuid, target_store bigint, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.active_checkout_attempt(subject uuid, include_handover boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.advance_delivery(target bigint, received boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.cancel_and_restock(subject uuid, target_order bigint, expected bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.cancel_customer_order(subject uuid, target_order bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.cancel_customer_order(subject uuid, target_order bigint, expected bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.capture_order_pack_measurement() FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.close_checkout_attempt(subject uuid, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.close_checkout_attempt(subject uuid, request_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_measured_pickup_order(subject uuid, target_store bigint, request_key uuid, item bigint, kind text, requested_base integer, expected_revision bigint, expected_rate bigint, expected_currency text, pickup_branch uuid, pickup_revision bigint, central_pickup jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.create_order(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text, req_service_area_id bigint, req_delivery_address text, req_recipient_name text) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.create_order_on_stock(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text, req_service_area_id bigint, req_delivery_address text, req_recipient_name text, req_stock_branch uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.create_order_on_stock_typed(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], req_handover_method text, req_service_area_id bigint, req_delivery_address text, req_recipient_name text, req_stock_branch uuid, req_kind text, expected_revision bigint, expected_rate bigint, expected_currency text) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.create_order_with_coupon(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.create_order_with_delivery_source(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.create_order_with_mixed_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint, wallet_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_mixed_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint, wallet_minor bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.create_order_with_pickup(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.create_order_with_pin(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_pin(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.create_order_with_saved_address(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_saved_address(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.create_order_with_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text, risk_confirmed boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.create_order_with_tender_internal(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.customer_order_page_ids(subject uuid, requested_state text, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_page_ids(subject uuid, requested_state text, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.customer_order_qualification(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_qualification(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.customer_order_request(subject uuid, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_request(subject uuid, request_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.enforce_store_city_hours() FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.finish_order_stock(target_order bigint, disposition text) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.guard_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.list_checkout_attempts(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.list_checkout_attempts(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer, before_journey uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.list_checkout_journeys(subject uuid, requested_limit integer, before_journey uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.mark_order_messages_read(subject uuid, target_order bigint, target_store bigint, through_message bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.mark_order_messages_read(subject uuid, target_order bigint, target_store bigint, through_message bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.measured_quantity_projection(target_order bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.operator_platform_analytics(window_days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.operator_platform_analytics(window_days integer) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.order_message_actor(subject uuid, target_order bigint, target_store bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.order_message_json(m commerce.order_messages) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.order_message_notification_history(subject uuid, target_store bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.order_message_notification_history(subject uuid, target_store bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.preserve_measured_evidence() FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.project_after_delivery_review(r commerce.after_delivery_reviews) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.read_checkout_journey(subject uuid, journey_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_checkout_journey(subject uuid, journey_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.read_order_audio(subject uuid, target_order bigint, target_store bigint, target_message bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_audio(subject uuid, target_order bigint, target_store bigint, target_message bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.read_order_document(subject uuid, target_order bigint, target_store bigint, target_message bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_document(subject uuid, target_order bigint, target_store bigint, target_message bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.read_order_messages(subject uuid, target_order bigint, target_store bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_messages(subject uuid, target_order bigint, target_store bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.record_measured_return_inspection(subject uuid, target_store bigint, target_order bigint, target_item bigint, kind text, received_base integer, action text, observed_condition text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.record_measured_return_inspection(subject uuid, target_store bigint, target_order bigint, target_item bigint, kind text, received_base integer, action text, observed_condition text) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.record_return_inspection(subject uuid, target_store bigint, target_order bigint, target_item bigint, action text, units integer, observed_condition text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.record_return_inspection(subject uuid, target_store bigint, target_order bigint, target_item bigint, action text, units integer, observed_condition text) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.record_return_inspection_legacy(subject uuid, target_store bigint, target_order bigint, target_item bigint, action text, units integer, observed_condition text) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.release_coupon_on_order_close() FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.request_after_delivery_review(subject uuid, target bigint, reported_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.request_after_delivery_review(subject uuid, target bigint, reported_reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.restore_order_stock(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.save_checkout_attempt(subject uuid, request_key uuid, reviewed jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.save_checkout_journey_store(subject uuid, journey_key uuid, request_key uuid, reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.save_checkout_journey_store(subject uuid, journey_key uuid, request_key uuid, reviewed jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.send_order_document(subject uuid, target_order bigint, target_store bigint, request_key uuid, content bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_order_document(subject uuid, target_order bigint, target_store bigint, request_key uuid, content bytea) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.send_order_message(subject uuid, target_order bigint, target_store bigint, request_key uuid, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_order_message(subject uuid, target_order bigint, target_store bigint, request_key uuid, message text) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.store_order_activity(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_order_activity(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.store_order_attention(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_order_attention(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.store_order_page_ids(subject uuid, target_store bigint, requested_state text, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_order_page_ids(subject uuid, target_store bigint, requested_state text, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.store_performance(subject uuid, target_store bigint, window_days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_performance(subject uuid, target_store bigint, window_days integer) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) TO scope_runtime;

REVOKE ALL ON FUNCTION commerce.unread_order_messages(subject uuid, target_store bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.unread_order_messages(subject uuid, target_store bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION content.banner_json(b content.banners) FROM PUBLIC;

REVOKE ALL ON FUNCTION content.eligible_published_banners() FROM PUBLIC;

REVOKE ALL ON FUNCTION content.list_category_icons(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION content.list_category_icons(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION content.list_published_banners() FROM PUBLIC;
GRANT ALL ON FUNCTION content.list_published_banners() TO scope_runtime;

REVOKE ALL ON FUNCTION content.lock_category_icon_operator(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION content.move_operator_banner(target bigint, expected bigint, neighbor bigint, neighbor_expected bigint, direction text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.move_operator_banner(target bigint, expected bigint, neighbor bigint, neighbor_expected bigint, direction text) TO scope_runtime;

REVOKE ALL ON FUNCTION content.operator_banner_image(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_banner_image(target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION content.operator_category_icon(subject uuid, version text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_category_icon(subject uuid, version text) TO scope_runtime;

REVOKE ALL ON FUNCTION content.operator_create_banner(p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_create_banner(p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) TO scope_runtime;

REVOKE ALL ON FUNCTION content.operator_list_banners() FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_list_banners() TO scope_runtime;

REVOKE ALL ON FUNCTION content.operator_update_banner(target_id bigint, expected_revision bigint, p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) FROM PUBLIC;
GRANT ALL ON FUNCTION content.operator_update_banner(target_id bigint, expected_revision bigint, p_title text, p_subtitle text, p_cta text, p_target text, p_tone text, p_status text, p_sort integer) TO scope_runtime;

REVOKE ALL ON FUNCTION content.public_banner_image(target bigint, version text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.public_banner_image(target bigint, version text) TO scope_runtime;

REVOKE ALL ON FUNCTION content.public_banner_page(before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION content.public_banner_page(before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION content.public_category_icon(version text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.public_category_icon(version text) TO scope_runtime;

REVOKE ALL ON FUNCTION content.save_category_icon(subject uuid, image bytea, label text, rights text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.save_category_icon(subject uuid, image bytea, label text, rights text) TO scope_runtime;

REVOKE ALL ON FUNCTION content.schedule_operator_banner(target bigint, expected bigint, starts timestamp with time zone, ends timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION content.schedule_operator_banner(target bigint, expected bigint, starts timestamp with time zone, ends timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION content.set_operator_banner_image(target bigint, expected bigint, image bytea, alt text, rights text, actor uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION content.set_operator_banner_image(target bigint, expected bigint, image bytea, alt text, rights text, actor uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION developer.create_credential(subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text, target_scopes text[], target_expires_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.create_credential(subject uuid, target_owner_scope text, target_key_prefix text, target_secret_hash text, target_scopes text[], target_expires_at timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION developer.create_webhook_endpoint(subject uuid, target_owner_scope text, target_url text, target_events text[], target_signing_secret_hash text) FROM PUBLIC;

REVOKE ALL ON FUNCTION developer.has_grant(subject uuid, required_capability text) FROM PUBLIC;

REVOKE ALL ON FUNCTION developer.has_scope_grant(subject uuid, cap text, target_scope text) FROM PUBLIC;

REVOKE ALL ON FUNCTION developer.list_credentials(subject uuid, target_scope text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.list_credentials(subject uuid, target_scope text) TO scope_runtime;

REVOKE ALL ON FUNCTION developer.list_redacted_deliveries(subject uuid, target_endpoint bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.list_redacted_deliveries(subject uuid, target_endpoint bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.revoke_credential(subject uuid, credential_id bigint, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.customer_review(subject uuid, target bigint, submitted text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.customer_review(subject uuid, target bigint, submitted text) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.decide_review(subject uuid, target bigint, decision text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.decide_review(subject uuid, target bigint, decision text, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.favorite_state(subject uuid, target bigint, desired boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.favorite_state(subject uuid, target bigint, desired boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.list_favorites(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.list_favorites(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.offer_favorite_state(subject uuid, target bigint, desired boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.offer_favorite_state(subject uuid, target bigint, desired boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.order_store_rating(subject uuid, target bigint, desired integer) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.order_store_rating(subject uuid, target bigint, desired integer) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.popular_offers(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.popular_offers(target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.public_reviews(target bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.public_reviews(target bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.review_json(v discovery.store_reviews, audience text) FROM PUBLIC;

REVOKE ALL ON FUNCTION discovery.review_operator(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION discovery.review_queue(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.review_queue(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.select_favorites(subject uuid, before_id bigint, wanted bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.select_favorites(subject uuid, before_id bigint, wanted bigint[]) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.select_offer_favorites(subject uuid, before_id bigint, wanted bigint[], target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.select_offer_favorites(subject uuid, before_id bigint, wanted bigint[], target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION discovery.store_rating(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.store_rating(target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.apply_captain_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.apply_captain_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.apply_payout_result_for_role(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text, role_name text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.apply_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.apply_synthetic_payout_result(operator_subject uuid, request_id uuid, provider text, wallet_ref uuid, owner_subject uuid, currency text, amount bigint, status text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.approve_captain_pay_policy(subject uuid, request_id uuid, currency text, amount_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.approve_captain_pay_policy(subject uuid, request_id uuid, currency text, amount_minor bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_coupon_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.attest_return_coupon_evidence_legacy(subject uuid, target_order bigint, target_item bigint, expected_version text, coupon_reviewed boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.attest_return_measured_evidence(subject uuid, target_order bigint, target_item bigint, expected_version text, reviewed_quantity jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.authorize_synthetic_wallet_reviewer(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.authorize_synthetic_wallet_reviewer(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.cancel_captain_synthetic_payout(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.cancel_captain_synthetic_payout(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.cancel_merchant_synthetic_payout(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.cancel_merchant_synthetic_payout(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.captain_earning(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_earning(subject uuid, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.captain_earning_json(e finance.synthetic_captain_earnings) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.captain_order_cash_due(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_order_cash_due(subject uuid, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.captain_pay_approver(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.captain_pay_policy_json(p finance.synthetic_captain_pay_policies) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.captain_synthetic_payout(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_payout(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.captain_synthetic_payout_destinations(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_payout_destinations(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.captain_synthetic_payout_dispatch(operator_subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_payout_dispatch(operator_subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.captain_synthetic_payouts(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_payouts(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.captain_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.captain_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.captain_synthetic_wallet_changes(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.capture_captain_pay_event() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.capture_preview_order_terms(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.check_synthetic_wallet_proof_freshness() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.checkout_agreement_at(target_store bigint, curr text, at_time timestamp with time zone) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.cod_custody_json(rec finance.cod_custody) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.cod_reserved_minor(account bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.collect_platform_cod(captain bigint, target_order bigint, request_key uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.confirm_captain_earnings(target bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.confirm_captain_pay_custody() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.consent_merchant_agreement_version(subject uuid, target_store bigint, target_version uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.consent_merchant_agreement_version(subject uuid, target_store bigint, target_version uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.credit_customer_wallet(operator_subject uuid, target_person bigint, request_key uuid, credit_amount bigint, curr text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_checkout_payment_readiness(target_store bigint, curr text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.customer_synthetic_topup(subject uuid, provider text, transfer_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_synthetic_topup(subject uuid, provider text, transfer_ref uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.customer_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.customer_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.customer_synthetic_wallet_changes(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.ensure_account(o_type text, o_id bigint, a_kind text, curr text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.has_verified_order_payment(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.hold_mixed_order_payment(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.hold_order_payment(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.hold_order_payment_fenced(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.hold_order_payment_fenced(subject uuid, target_order bigint, request_key uuid, expected_revision bigint, expected_amount bigint, expected_currency text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_json(target_order bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.legacy_captain_pay_candidates(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.legacy_captain_pay_resolution_json(r finance.legacy_captain_pay_resolutions) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.list_captain_cod_custody(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_cod_custody(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_captain_earnings(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_earnings(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_captain_synthetic_payouts(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_synthetic_payouts(operator_subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_captain_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_synthetic_wallet_changes(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_merchant_agreement_versions(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_merchant_agreement_versions(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_merchant_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_merchant_synthetic_wallet_changes(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_operator_captain_earnings(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_captain_earnings(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_operator_captain_pay_policies(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_captain_pay_policies(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_operator_cod_custody(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_cod_custody(operator_subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_operator_legacy_captain_pay(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_legacy_captain_pay(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_operator_shopping_evidence(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_shopping_evidence(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_operator_shopping_evidence_filtered(subject uuid, before_id bigint, policy_only boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_shopping_evidence_filtered(subject uuid, before_id bigint, policy_only boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_operator_store_commission_policies(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_operator_store_commission_policies(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_synthetic_payouts(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_synthetic_payouts(operator_subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.list_synthetic_wallet_changes(operator_subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_synthetic_wallet_changes(operator_subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.lock_synthetic_merchant_wallet_actor(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_store_payment_readiness(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.merchant_synthetic_payout(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_payout(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.merchant_synthetic_payout_destinations(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_payout_destinations(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.merchant_synthetic_payouts(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_payouts(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.merchant_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.merchant_synthetic_wallet_changes(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.merchant_synthetic_wallet_changes(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.mixed_wallet_held(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.mixed_wallet_hold_evidence(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.mixed_wallet_release_evidence(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.next_entry(idem_key text, ref_type text, ref_id bigint, curr text, amt bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.operator_account_reconciliation(subject uuid, target_account bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_account_reconciliation(subject uuid, target_account bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_captain_earning(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_captain_earning(subject uuid, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_captain_synthetic_payout(operator_subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_captain_synthetic_payout(operator_subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_captain_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_captain_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_entry_reconciliation(subject uuid, target_entry bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_entry_reconciliation(subject uuid, target_entry bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_legacy_captain_pay(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_legacy_captain_pay(subject uuid, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_merchant_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_merchant_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_synthetic_payout(operator_subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_synthetic_payout(operator_subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_synthetic_topup(subject uuid, provider text, transfer_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_synthetic_topup(subject uuid, provider text, transfer_ref uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.operator_synthetic_wallet_change(subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.operator_synthetic_wallet_change(subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.order_payment_source(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.order_tender_for_party(subject uuid, target_order bigint, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_candidate_legacy(target_order bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_json(target_order bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.payout_dispatch_for_role(operator_subject uuid, request_id uuid, role_name text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.payout_for_role(operator_subject uuid, request_id uuid, role_name text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.payout_post(request_id uuid, role text, owner_id bigint, currency text, amount bigint, phase text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.payouts_for_role(operator_subject uuid, role_name text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.platform_cash_selected(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.preserve_agreement_evidence() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.preserve_synthetic_wallet_change() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.preview_operator_agreements(subject uuid, target_store bigint, sample_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.preview_operator_agreements(subject uuid, target_store bigint, sample_minor bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.read_active_order_payment(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_active_order_payment(subject uuid, target_order bigint, request_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.read_order_payment_attempt(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_order_payment_attempt(subject uuid, target_order bigint, request_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.read_order_settlement(operator_subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_order_settlement(operator_subject uuid, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_partial_inspected_wallet_refund(subject uuid, target_order bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.read_return_payment_evidence(subject uuid, before_order bigint, before_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_return_payment_evidence(subject uuid, before_order bigint, before_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.reconcile_synthetic_topup(operator_subject uuid, provider text, transfer_ref uuid, wallet_ref uuid, outcome text, currency text, gross bigint, fee bigint, net bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.reconcile_synthetic_topup(operator_subject uuid, provider text, transfer_ref uuid, wallet_ref uuid, outcome text, currency text, gross bigint, fee bigint, net bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.record_cod_collection(subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.record_cod_collection(subject uuid, target_order bigint, request_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.refund_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.refund_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.refund_partial_inspected_wallet_order(subject uuid, target_order bigint, target_item bigint, request_key uuid, expected_version text, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.register_captain_wallet_request() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.register_payout_identity() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.register_synthetic_wallet_owner() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.register_synthetic_wallet_proof() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.register_synthetic_wallet_request() FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.release_if_held(subject uuid, target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.release_order_hold(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.release_order_hold(subject uuid, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.release_platform_cod(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.request_captain_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_captain_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.request_captain_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_captain_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.request_merchant_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_merchant_synthetic_payout(subject uuid, request_id uuid, provider text, currency text, amount bigint, binding_version bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.request_merchant_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_merchant_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.request_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.request_synthetic_wallet_change(subject uuid, request_id uuid, provider text, wallet_ref uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.reserve_platform_cod(target_order bigint, captain bigint, revision bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.resolve_legacy_captain_pay(subject uuid, request_id uuid, target_order bigint, assignment_revision bigint, policy_version bigint, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.resolve_legacy_captain_pay(subject uuid, request_id uuid, target_order bigint, assignment_revision bigint, policy_version bigint, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.return_captured_coupon_snapshot(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.return_evidence_attestation(target_order bigint, target_item bigint, current_version text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.return_evidence_snapshot(target_order bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.return_evidence_snapshot_legacy(target_order bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.return_evidence_version(snapshot jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.review_captain_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_captain_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.review_captain_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_captain_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.review_merchant_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_merchant_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.review_payout_for_role(operator_subject uuid, request_id uuid, decision text, reason text, role_name text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.review_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_synthetic_payout(operator_subject uuid, request_id uuid, decision text, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.review_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.review_synthetic_wallet_change(operator_subject uuid, request_id uuid, decision text, reason text, proof_id uuid, proof_subject uuid, proof_provider text, proof_wallet uuid, proof_expires timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.set_store_commission_policy(subject uuid, target_store bigint, bps integer, expected_revision bigint, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.set_store_commission_policy(subject uuid, target_store bigint, bps integer, expected_revision bigint, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.settle_cod_handover(operator_subject uuid, target_order bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.settle_cod_handover(operator_subject uuid, target_order bigint, request_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.settle_completed_order(subject uuid, target_store bigint, target_order bigint, commission_bps integer) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.settle_order_by_policy(operator_subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.settle_order_by_policy(operator_subject uuid, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.store_commission_policy_json(target_store bigint, store_name text, bps integer, revision bigint, can_manage boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_captain_wallet_actor(subject uuid, lock_person boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_captain_wallet_change_json(target uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_merchant_wallet_actor(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_merchant_wallet_change_json(target uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_payout_dispatch(operator_subject uuid, request_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.synthetic_payout_dispatch(operator_subject uuid, request_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION finance.synthetic_payout_json(target uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_payout_post(request_id uuid, merchant_id bigint, currency text, amount bigint, phase text) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_payout_reviewer_person(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_refund_approver(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_wallet_change_json(target uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.synthetic_wallet_reviewer_person(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION finance.track_captain_coverage_total() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.acknowledge_arrival(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.acknowledge_arrival(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.activate_vehicle_assignment(subject uuid, request_id uuid, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.activate_vehicle_assignment(subject uuid, request_id uuid, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.advance_shopping_group(target bigint, reservation bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.arrival_json(a fulfillment.delivery_arrivals, viewer text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.arrival_queue(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.arrival_queue(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.assignment_document_json(d fulfillment.assignment_documents) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.begin_arrival(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.begin_arrival(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.captain_maintenance_reminder(subject uuid, write_reminder boolean, expected bigint, due date) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_maintenance_reminder(subject uuid, write_reminder boolean, expected bigint, due date) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.captain_vehicle_inspections(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_vehicle_inspections(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.captain_vehicle_inspections_before(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_vehicle_inspections_before(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.captain_vehicle_safety_holds(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.captain_vehicle_safety_holds(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.capture_pickup_location() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.check_vehicle_assignment_policy(service_name text, v fulfillment.registered_vehicles, ride_class text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.claim_with_vehicle(subject uuid, target_order bigint, expected bigint, vehicle_id bigint, selection_revision bigint, identity_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.claim_with_vehicle(subject uuid, target_order bigint, expected bigint, vehicle_id bigint, selection_revision bigint, identity_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.clear_finished_location() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.clear_live_location(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.clear_live_location(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.clear_live_location_session(subject uuid, target bigint, session_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.clear_live_location_session(subject uuid, target bigint, session_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.eligible_store_vehicle(p_captain bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.fence_suspended_location() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.finish_vehicle_assignment(task_kind text, p_task_id bigint, p_reservation_id bigint, p_outcome text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.fuel_report_json(r fulfillment.vehicle_fuel_reports) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.get_captain_vehicle(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_captain_vehicle(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.get_captain_vehicle_service_policy(subject uuid, service_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_captain_vehicle_service_policy(subject uuid, service_name text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.get_operator_vehicle_service_policy(subject uuid, service_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_operator_vehicle_service_policy(subject uuid, service_name text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.guard_captain_assignment() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.guard_reserved_vehicle_identity() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.guard_shopping_custody() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.guard_vehicle_assignment_task() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.inspection_report_json(r fulfillment.vehicle_inspection_reports) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.invalidate_vehicle_document_reviews() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.legacy_vehicle_hold_binding_json(b fulfillment.legacy_vehicle_hold_bindings) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.list_captain_assignment_documents(subject uuid, p_vehicle_id bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_captain_assignment_documents(subject uuid, p_vehicle_id bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.list_captain_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_captain_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.list_captain_vehicle_documents(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_captain_vehicle_documents(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.list_operator_assignment_documents(subject uuid, p_captain_id bigint, p_vehicle_id bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_operator_assignment_documents(subject uuid, p_captain_id bigint, p_vehicle_id bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.list_operator_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_operator_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.list_registered_vehicles(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_registered_vehicles(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.list_store_bthwani_candidates(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_store_bthwani_candidates(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.list_vehicle_identity_authorities(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_vehicle_identity_authorities(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.list_vehicle_registry_reviews(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_vehicle_registry_reviews(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.offer_to_bthwani_captain(subject uuid, target_store bigint, target_order bigint, expected bigint, selected_captain bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.offer_to_bthwani_captain(subject uuid, target_store bigint, target_order bigint, expected bigint, selected_captain bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.operator_list_vehicle_documents() FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_list_vehicle_documents() TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.operator_list_vehicles() FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_list_vehicles() TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.operator_review_vehicle(target_captain bigint, expected_revision bigint, next_state text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_review_vehicle(target_captain bigint, expected_revision bigint, next_state text, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.operator_review_vehicle_document(target_captain bigint, d_type text, expected_revision bigint, next_state text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_review_vehicle_document(target_captain bigint, d_type text, expected_revision bigint, next_state text, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_document_contexts() FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_vehicle_document_contexts() TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_inspections() FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_vehicle_inspections() TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_inspections_before(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_vehicle_inspections_before(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.operator_vehicle_safety_holds(subject uuid, captain bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_vehicle_safety_holds(subject uuid, captain bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.place_registered_vehicle_hold(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_reason text, p_return_conditions text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.place_registered_vehicle_hold(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_reason text, p_return_conditions text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.place_vehicle_safety_hold(subject uuid, request_key uuid, captain bigint, expected_revision bigint, hold_reason text, conditions text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.place_vehicle_safety_hold(subject uuid, request_key uuid, captain bigint, expected_revision bigint, hold_reason text, conditions text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.publish_vehicle_service_policy(subject uuid, request_id uuid, service_name text, expected_version bigint, rules jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.publish_vehicle_service_policy(subject uuid, request_id uuid, service_name text, expected_version bigint, rules jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.read_arrival(subject uuid, target bigint, actor text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.read_arrival(subject uuid, target bigint, actor text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.read_live_location(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.read_live_location(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.reconcile_legacy_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_vehicle_id bigint, p_identity_revision bigint, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.reconcile_legacy_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_vehicle_id bigint, p_identity_revision bigint, p_note text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.record_arrival(subject uuid, target bigint, challenge uuid, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.record_arrival(subject uuid, target bigint, challenge uuid, lat double precision, lon double precision) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.record_shopping_proof_command(actor bigint, key uuid, args jsonb, result jsonb, digest text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.record_vehicle_fuel(subject uuid, request_key uuid, captain bigint, expected_revision bigint, fuel text, volume bigint, odometer bigint, filled date, source text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.record_vehicle_fuel(subject uuid, request_key uuid, captain bigint, expected_revision bigint, fuel text, volume bigint, odometer bigint, filled date, source text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.register_vehicle(subject uuid, request_id uuid, vehicle_type text, plate text, model text, color text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.register_vehicle(subject uuid, request_id uuid, vehicle_type text, plate text, model text, color text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.registered_vehicle_hold_json(h fulfillment.registered_vehicle_holds) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.registered_vehicle_json(v fulfillment.registered_vehicles, operator_view boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.release_registered_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_expected_revision bigint, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.release_registered_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_expected_revision bigint, p_note text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.release_vehicle_safety_hold(subject uuid, request_key uuid, hold_id bigint, expected_revision bigint, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.release_vehicle_safety_hold(subject uuid, request_key uuid, hold_id bigint, expected_revision bigint, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.reoffer_automatic(subject uuid, target_store bigint, target_order bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.reoffer_automatic(subject uuid, target_store bigint, target_order bigint, expected bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.reserve_vehicle_assignment(task_kind text, p_task_id bigint, p_claim_revision bigint, p_captain bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint, p_ride_class text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.resolve_arrival(subject uuid, target bigint, explanation text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.resolve_arrival(subject uuid, target bigint, explanation text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.review_assignment_document(subject uuid, request_id uuid, p_doc_id bigint, p_expected_revision bigint, p_decision text, p_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.review_assignment_document(subject uuid, request_id uuid, p_doc_id bigint, p_expected_revision bigint, p_decision text, p_note text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.review_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, decision text, note text, identity_namespace text, identity_reference text, canonical_vehicle_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.review_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, decision text, note text, identity_namespace text, identity_reference text, canonical_vehicle_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.revoke_location_session(target bigint, person bigint, session_key uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.rotate_proof() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.select_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_selection_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.select_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_selection_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.set_store_captain(subject uuid, target_store bigint, target_captain bigint, is_active boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.set_store_captain(subject uuid, target_store bigint, target_captain bigint, is_active boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.shopping_group_json(g fulfillment.shopping_groups) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.shopping_group_replay(actor bigint, key uuid, op text, args jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.shopping_vehicle(captain bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.shopping_vehicle_for(captain bigint, own_reservation bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.shopping_vehicle_snapshot(captain bigint, own_reservation bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.start_live_location(subject uuid, target bigint, session_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.start_live_location(subject uuid, target bigint, session_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.submit_captain_assignment_document(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_doc_type text, p_doc_number text, p_expires_on date, p_expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.submit_captain_assignment_document(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_doc_type text, p_doc_number text, p_expires_on date, p_expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, expected_vehicle_revision bigint, finding text, observation text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, expected_vehicle_revision bigint, finding text, observation text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.sync_legacy_vehicle_registry() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint, action text, target_store bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.transition_with_vehicle(subject uuid, target_order bigint, expected bigint, action text, target_store bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.upsert_captain_vehicle(subject uuid, v_type text, v_plate text, v_model text, v_color text, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.upsert_captain_vehicle(subject uuid, v_type text, v_plate text, v_model text, v_color text, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.upsert_captain_vehicle_document(subject uuid, d_type text, d_number text, d_expires date, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.upsert_captain_vehicle_document(subject uuid, d_type text, d_number text, d_expires date, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.validate_vehicle_service_policy(service_name text, rules jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_actor(subject uuid, required_role text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_policy_snapshot(service_name text, v fulfillment.registered_vehicles, ride_class text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_assignment_replay(actor bigint, key uuid, scope_name text, intent jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_document_json(d fulfillment.captain_vehicle_documents) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_fuel_page(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.vehicle_fuel_page(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION fulfillment.vehicle_json(v fulfillment.captain_vehicles) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_captain(subject uuid, write_access boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_fields_valid(t text, p text, m text, c text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_replay(actor bigint, key uuid, intent jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_reviewer(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_snapshot() FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_safety_hold_json(h fulfillment.vehicle_safety_holds) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.vehicle_service_policy_json(service_name text) FROM PUBLIC;

REVOKE ALL ON FUNCTION fulfillment.write_live_location(subject uuid, target bigint, session_key uuid, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.write_live_location(subject uuid, target bigint, session_key uuid, lat double precision, lon double precision) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.clear_changed_address_pin() FROM PUBLIC;

REVOKE ALL ON FUNCTION geography.create_city(subject uuid, country text, display_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.create_city(subject uuid, country text, display_name text) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.create_customer_address(subject uuid, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.create_customer_address(subject uuid, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.create_customer_address_with_pin(subject uuid, label text, area bigint, address_text text, recipient text, is_default boolean, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.create_customer_address_with_pin(subject uuid, label text, area bigint, address_text text, recipient text, is_default boolean, lat double precision, lon double precision) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.create_service_area(subject uuid, parent_city bigint, display_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.create_service_area(subject uuid, parent_city bigint, display_name text) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.delete_customer_address(subject uuid, target_id bigint, expected_rev bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.delete_customer_address(subject uuid, target_id bigint, expected_rev bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.require_active_service_areas(pickup bigint, dropoff bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION geography.store_allowed_for_city_hours(target_store bigint, target_city_id bigint, handover_method text, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.store_allowed_for_city_hours(target_store bigint, target_city_id bigint, handover_method text, instant timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.update_city(subject uuid, target bigint, expected bigint, country text, display_name text, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.update_city(subject uuid, target bigint, expected bigint, country text, display_name text, enabled boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.update_customer_address(subject uuid, target_id bigint, expected_rev bigint, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.update_customer_address(subject uuid, target_id bigint, expected_rev bigint, addr_label text, area_id bigint, addr_text text, recipient text, make_default boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.update_customer_address_with_pin(subject uuid, target bigint, expected bigint, label text, area bigint, address_text text, recipient text, is_default boolean, pin_provided boolean, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.update_customer_address_with_pin(subject uuid, target bigint, expected bigint, label text, area bigint, address_text text, recipient text, is_default boolean, pin_provided boolean, lat double precision, lon double precision) TO scope_runtime;

REVOKE ALL ON FUNCTION geography.update_service_area(subject uuid, target bigint, expected bigint, display_name text, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.update_service_area(subject uuid, target bigint, expected bigint, display_name text, enabled boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION identity.apply_captain(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.apply_captain(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION identity.apply_merchant(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.apply_merchant(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text) TO scope_runtime;

REVOKE ALL ON FUNCTION identity.list_store_staff(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.list_store_staff(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION identity.register_person(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.register_person(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION identity.remember_retired_subject() FROM PUBLIC;

REVOKE ALL ON FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION identity.store_owner_person_id(subject uuid, target_store bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION identity.store_staff_capabilities(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.store_staff_capabilities(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION identity.store_staff_json(g identity.store_staff_grants) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.adjust_measured_stock_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.adjust_measured_stock_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.adjust_stock_lot_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.allocate_reservation_lots() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.approve_measured_stock_count(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.approve_measured_stock_count(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.approve_stock_count_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.assemble_bundle(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.assemble_bundle(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.assemble_bundle_at_location_legacy(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.assemble_bundle_with_lot(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.assemble_bundle_with_lot(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.cancel_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.capture_purchase_kind() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.capture_purchase_unit_epoch() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.check_lot_recount() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.count_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.count_central_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.count_lot_quantities(stock uuid, lot uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.count_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.count_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.count_measured_central_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.count_measured_central_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.count_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, lot uuid, expected bigint, physical integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.create_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.create_purchase_batch(subject uuid, target_store bigint, request_key uuid, supplier uuid, lines jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_purchase_batch(subject uuid, target_store bigint, request_key uuid, supplier uuid, lines jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.create_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.create_reviewed_purchase_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.create_supplier(subject uuid, target_store bigint, request_key uuid, supplier_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_supplier(subject uuid, target_store bigint, request_key uuid, supplier_name text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.create_supplier_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_supplier_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.create_supplier_purchase_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.fence_changed_reservation_lots() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.finish_reservation(target_order bigint, target_stock uuid, disposition text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.guard_expired_delivery_pickup() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.guard_fixed_pack_unit() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.guard_variable_sale_unit() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.has_counted_lots(stock uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.has_expired_order_lots(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.initialize_available(target_sku uuid, stock_unit text, quantity integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.is_variable_offer(target_store bigint, target_item bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.lock_delivery_stock_for_count() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.measured_base_unit(kind text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.measured_purchase_matches(target_store bigint, target_offer bigint, kind text, order_key uuid, target_stock uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.measured_stock_locations(subject uuid, target_store bigint, target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.measured_stock_locations(subject uuid, target_store bigint, target_offer bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_bundle_assembly(subject uuid, target_store bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_bundle_assembly(subject uuid, target_store bigint, request_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_bundle_availability(subject uuid, target_store bigint, items bigint[], units integer[]) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_bundle_availability(subject uuid, target_store bigint, items bigint[], units integer[]) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_bundle_availability_at_location(subject uuid, target_store bigint, items bigint[], units integer[], branch uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_bundle_availability_at_location(subject uuid, target_store bigint, items bigint[], units integer[], branch uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_count_approval_history(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, before_basis bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_count_approval_history(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, before_basis bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_lot_count_page(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_lot_count_page(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, after_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_order_stock_review(subject uuid, target_store bigint, target_order bigint, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_order_stock_review(subject uuid, target_store bigint, target_order bigint, after_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_shipment_expiry_review(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_shipment_expiry_review(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_shipment_lot_page(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_shipment_lot_page(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_stock_locations(subject uuid, target_store bigint, target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_locations(subject uuid, target_store bigint, target_offer bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_stock_movements(subject uuid, target_store bigint, target_item bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_movements(subject uuid, target_store bigint, target_item bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.owner_stock_reservations(subject uuid, target_store bigint, target_item bigint, before_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_stock_reservations(subject uuid, target_store bigint, target_item bigint, before_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.preserve_purchase_identity() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.protect_shipment_unit() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_actor(subject uuid, target_store bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_batch_json(b inventory.purchase_batches, progress boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.purchase_lot_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_lot_json(l inventory.purchase_receipt_lots) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.purchase_lot_search(subject uuid, target_store bigint, code text, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_lot_search(subject uuid, target_store bigint, code text, before_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.purchase_order_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.purchase_receipt_history(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_receipt_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_receipt_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.purchase_rejection_history(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_rejection_json(r inventory.purchase_delivery_rejections) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.purchase_rejection_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_rejection_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.put_stock_lots(stock uuid, lots jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.receive_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.receive_measured_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_measured_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.receive_measured_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_measured_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.receive_purchase_lot_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.receive_purchase_order_base(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.receive_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.receive_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.record_received_lot() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.record_stock_shipment(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.record_stock_shipment(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.record_stock_shipment_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.record_stock_shipment_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.record_stock_shipment_lot_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.recount_available(target_stock uuid, stock_unit text, new_quantity integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.reject_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.reject_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.reject_purchase_delivery_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.replace_expired_order_lots(target_order bigint, expected bigint, actor bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.replenishment_evidence(subject uuid, target_store bigint, target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.replenishment_evidence(subject uuid, target_store bigint, target_offer bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.reserve(target_order bigint, target_stock uuid, stock_unit text, demand integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.saleable_lot_qty(stock uuid, available integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.set_supplier_active(subject uuid, target_store bigint, supplier uuid, expected bigint, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.set_supplier_active(subject uuid, target_store bigint, supplier uuid, expected bigint, enabled boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.shipment_events(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.shipment_events(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.shipment_json(s inventory.stock_shipments) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.shipment_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.shipment_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.shipment_stock_lots() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.stock_in_delivery_custody(stock uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.stock_movements_page(target_stock uuid, before_id bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.stock_reservations_page(target_stock uuid, before_at timestamp with time zone, before_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.supplier_json(s inventory.suppliers) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.supplier_page(subject uuid, target_store bigint, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.supplier_page(subject uuid, target_store bigint, after_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.take_stock_lots(stock uuid, units integer, original integer, allow_expired boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.transfer_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.transfer_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, branch uuid, flow text, units integer, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.transfer_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, branch uuid, flow text, units integer, expected bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION inventory.transfer_stock_lots() FROM PUBLIC;

REVOKE ALL ON FUNCTION inventory.validate_variable_sale_unit() FROM PUBLIC;

REVOKE ALL ON FUNCTION logistics.approve_customer_parcel_quote(subject uuid, target_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.approve_customer_parcel_quote(subject uuid, target_id bigint, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.cancel_customer_parcel(subject uuid, target_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.cancel_customer_parcel(subject uuid, target_id bigint, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.captain_list_parcels(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_list_parcels(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.captain_report_parcel_exception(subject uuid, target_id bigint, expected_revision bigint, reason text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_report_parcel_exception(subject uuid, target_id bigint, expected_revision bigint, reason text, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.captain_transition_parcel(subject uuid, target_id bigint, expected_revision bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_transition_parcel(subject uuid, target_id bigint, expected_revision bigint, action text) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.captain_transition_parcel_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_transition_parcel_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.check_parcel_policy() FROM PUBLIC;

REVOKE ALL ON FUNCTION logistics.confirm_customer_parcel_delivery(subject uuid, target_id bigint, expected_revision bigint, proof text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.confirm_customer_parcel_delivery(subject uuid, target_id bigint, expected_revision bigint, proof text) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.create_parcel_request(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, recip text, descr text, req uuid, p_item_type text, p_size_class text, p_weight_grams integer, p_fragile boolean, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.create_parcel_request(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, recip text, descr text, req uuid, p_item_type text, p_size_class text, p_weight_grams integer, p_fragile boolean, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.get_parcel_policy(subject uuid, operator_view boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.get_parcel_submission(subject uuid, req uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.get_parcel_submission(subject uuid, req uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.keep_parcel_policy_version() FROM PUBLIC;

REVOKE ALL ON FUNCTION logistics.list_customer_parcels(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.list_customer_parcels(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.operator_list_parcels() FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_list_parcels() TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.operator_resolve_parcel_exception(target_id bigint, expected_revision bigint, next_status text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_resolve_parcel_exception(target_id bigint, expected_revision bigint, next_status text, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.operator_update_parcel(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_update_parcel(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.operator_update_parcel_expiry(target_id bigint, expected_revision bigint, next_status text, q_minor bigint, q_currency text, note text, expires_at timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.parcel_json(p logistics.parcel_requests) FROM PUBLIC;

REVOKE ALL ON FUNCTION logistics.parcel_policy_actor(subject uuid, require_operator boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION logistics.parcel_policy_json(p logistics.parcel_policy_versions) FROM PUBLIC;

REVOKE ALL ON FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, reasons text[]) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.publish_parcel_policy(subject uuid, request_key uuid, expected_version bigint, item_types text[], size_classes text[], max_grams integer, reasons text[]) TO scope_runtime;

REVOKE ALL ON FUNCTION logistics.rotate_parcel_handoff() FROM PUBLIC;

REVOKE ALL ON FUNCTION logistics.snapshot_parcel_policy() FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.appearance_access(subject uuid, target bigint, operator_mode boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.assign_store_category(subject uuid, target bigint, expected bigint, category bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.assign_store_category(subject uuid, target bigint, expected bigint, category bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.branch_pickup_listed(enabled boolean, public_address boolean, area_active boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.change_appearance(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, restore bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.change_appearance(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, restore bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.change_store_media(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, image bytea, restore bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.change_store_media(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, image bytea, restore bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.clear_store_discovery_location() FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.create_draft(subject uuid, request_key uuid, display_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.create_draft(subject uuid, request_key uuid, display_name text) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.discovery_category_json(c merchants.discovery_categories) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.discovery_category_page(subject uuid, include_inactive boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.list_store_branches(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.list_store_branches(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.lock_category_operator(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.manage_discovery_category(subject uuid, target bigint, request_key uuid, expected bigint, payload jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.order_discovery_categories(subject uuid, ordered jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.order_discovery_categories(subject uuid, ordered jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.preview_branch_pickup(subject uuid, target bigint, branch uuid, area bigint, enabled boolean, public_address boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.preview_branch_pickup(subject uuid, target bigint, branch uuid, area bigint, enabled boolean, public_address boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.preview_store_area(subject uuid, target bigint, area bigint, proposed bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.preview_store_area(subject uuid, target bigint, area bigint, proposed bigint[]) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.preview_store_schedule(subject uuid, target bigint, enabled boolean, hours jsonb, closures jsonb, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.preview_store_schedule(subject uuid, target bigint, enabled boolean, hours jsonb, closures jsonb, instant timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.public_appearance(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_appearance(target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.public_pickup_locations(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_pickup_locations(target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.public_store_media(targets bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_store_media(targets bigint[]) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.public_store_media_image(target bigint, kind text, digest text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_store_media_image(target bigint, kind text, digest text) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.read_appearance(subject uuid, target bigint, operator_mode boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.read_appearance(subject uuid, target bigint, operator_mode boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.read_store_media(subject uuid, target bigint, operator_mode boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.read_store_media(subject uuid, target bigint, operator_mode boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_categorized_draft(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.save_pickup_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean, publish_pickup boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_pickup_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean, publish_pickup boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.save_store_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_store_branch(subject uuid, target bigint, branch uuid, expected bigint, branch_name text, street text, area bigint, requested_enabled boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.schedule_open_at(schedule_enabled boolean, schedule jsonb, closed_dates date[], instant timestamp with time zone) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.set_marketplace_consent(subject uuid, target bigint, expected bigint, allowed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_marketplace_consent(subject uuid, target bigint, expected bigint, allowed boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.set_store_availability(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, next_schedule_enabled boolean, next_weekly_hours jsonb, next_closed_dates jsonb, next_service_area_ids bigint[], next_store_delivery_enabled boolean, next_platform_delivery_enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_availability(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, next_schedule_enabled boolean, next_weekly_hours jsonb, next_closed_dates jsonb, next_service_area_ids bigint[], next_store_delivery_enabled boolean, next_platform_delivery_enabled boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.set_store_availability_with_city(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, schedule_enabled boolean, weekly_hours jsonb, closed_dates jsonb, service_area_ids bigint[], store_delivery_enabled boolean, platform_delivery_enabled boolean, city bigint, policy text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_availability_with_city(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, schedule_enabled boolean, weekly_hours jsonb, closed_dates jsonb, service_area_ids bigint[], store_delivery_enabled boolean, platform_delivery_enabled boolean, city bigint, policy text) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.set_store_search_indexing(subject uuid, target bigint, expected bigint, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_search_indexing(subject uuid, target bigint, expected bigint, enabled boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.store_category_assignments(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_category_assignments(subject uuid, after_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.store_media_preview(target bigint, value jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.store_media_revision(subject uuid, target bigint, revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_media_revision(subject uuid, target bigint, revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.store_schedule_open(target bigint, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_schedule_open(target bigint, instant timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION merchants.valid_appearance(value jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.valid_schedule_closure_dates(target jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.valid_service_area_ids(target bigint[]) FROM PUBLIC;

REVOKE ALL ON FUNCTION merchants.valid_weekly_hours(target jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.valid_weekly_hours(target jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.approve_customer_ride_fare(subject uuid, target_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.approve_customer_ride_fare(subject uuid, target_id bigint, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.cancel_customer_ride(subject uuid, target_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.cancel_customer_ride(subject uuid, target_id bigint, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.captain_list_rides(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.captain_list_rides(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.captain_transition_ride(subject uuid, target_id bigint, expected_revision bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.captain_transition_ride(subject uuid, target_id bigint, expected_revision bigint, action text) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.captain_transition_ride_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.captain_transition_ride_with_vehicle(subject uuid, target_id bigint, expected_revision bigint, action text, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.customer_ride_history(subject uuid, before_id bigint, exact_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.customer_ride_history(subject uuid, before_id bigint, exact_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.get_ride_submission(subject uuid, req uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.get_ride_submission(subject uuid, req uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.list_customer_rides(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.list_customer_rides(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.operator_list_rides() FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.operator_list_rides() TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.operator_quote_ride(target_id bigint, expected_revision bigint, amount bigint, currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.operator_quote_ride(target_id bigint, expected_revision bigint, amount bigint, currency text) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.rate_customer_ride(subject uuid, target_id bigint, score bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.rate_customer_ride(subject uuid, target_id bigint, score bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision) TO scope_runtime;

REVOKE ALL ON FUNCTION mobility.ride_json(r mobility.rides) FROM PUBLIC;

REVOKE ALL ON FUNCTION notifications.authorize_android(job bigint, lease uuid, sent_token text) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.authorize_android(job bigint, lease uuid, sent_token text) TO scope_runtime;

REVOKE ALL ON FUNCTION notifications.can_receive(device notifications.android_devices, message commerce.order_messages) FROM PUBLIC;

REVOKE ALL ON FUNCTION notifications.can_receive_offer(device notifications.android_devices, target bigint, expires timestamp with time zone) FROM PUBLIC;

REVOKE ALL ON FUNCTION notifications.claim_android(lease uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.claim_android(lease uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION notifications.customer_address_bell(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.customer_address_bell(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION notifications.delivery_arrival_mode(target bigint, moment timestamp with time zone) FROM PUBLIC;

REVOKE ALL ON FUNCTION notifications.enqueue_captain_offer() FROM PUBLIC;

REVOKE ALL ON FUNCTION notifications.enqueue_order_message() FROM PUBLIC;

REVOKE ALL ON FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.finish_android(job bigint, lease uuid, sent_token text, outcome text) TO scope_runtime;

REVOKE ALL ON FUNCTION notifications.register_android(subject uuid, installation uuid, role_value text, token_value text) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.register_android(subject uuid, installation uuid, role_value text, token_value text) TO scope_runtime;

REVOKE ALL ON FUNCTION notifications.remove_android(subject uuid, installation uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.remove_android(subject uuid, installation uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION notifications.set_customer_address_bell(subject uuid, target bigint, expected bigint, requested_mode text, quiet_start integer, quiet_end integer) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.set_customer_address_bell(subject uuid, target bigint, expected bigint, requested_mode text, quiet_start integer, quiet_end integer) TO scope_runtime;

REVOKE ALL ON FUNCTION notifications.valid_role(person bigint, role_name text) FROM PUBLIC;

REVOKE ALL ON FUNCTION operators.set_captain_state(operator_subject uuid, target_person bigint, is_active boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION operators.set_captain_state(operator_subject uuid, target_person bigint, is_active boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION operators.set_merchant_state(operator_subject uuid, target_person bigint, new_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION operators.set_merchant_state(operator_subject uuid, target_person bigint, new_state text) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.campaign_json(c promotions.campaigns) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.campaign_results(subject uuid, target_store bigint, days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.campaign_results(subject uuid, target_store bigint, days integer) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.campaign_results_data(target_store bigint, days integer) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.coupon_json(c promotions.coupons) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.create_campaign(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_campaign(subject uuid, target_store bigint, target_coupon bigint, campaign_title text, starts timestamp with time zone, ends timestamp with time zone, opt_in boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.create_store_coupon(subject uuid, target_store bigint, coupon_code text, coupon_title text, d_type text, d_value bigint, d_currency text, min_sub bigint, max_red integer, is_active boolean, s_at timestamp with time zone, e_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.create_store_coupon(subject uuid, target_store bigint, coupon_code text, coupon_title text, d_type text, d_value bigint, d_currency text, min_sub bigint, max_red integer, is_active boolean, s_at timestamp with time zone, e_at timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.evaluate_coupon(c promotions.coupons, subtotal_minor bigint, order_currency text) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.feature_campaign(subject uuid, target bigint, expected bigint, is_featured boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.feature_campaign(subject uuid, target bigint, expected bigint, is_featured boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.featured_campaigns() FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.featured_campaigns() TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.list_store_coupons(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.list_store_coupons(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.operator_campaign_results(subject uuid, days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.operator_campaign_results(subject uuid, days integer) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.operator_campaigns() FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.operator_campaigns() TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.operator_list_coupons() FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.operator_list_coupons() TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.order_redemption_for_customer(subject uuid, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.order_redemption_for_customer(subject uuid, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.order_redemption_for_store(subject uuid, target_store bigint, target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.order_redemption_for_store(subject uuid, target_store bigint, target_order bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.owns_store(subject uuid, target_store bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.percent_discount_minor(subtotal bigint, bps bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.preview_store_coupon(subject uuid, target_store bigint, code text, title text, kind text, value bigint, currency text, minimum bigint, maximum integer, active boolean, starts timestamp with time zone, expires timestamp with time zone, subtotal bigint, order_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.preview_store_coupon(subject uuid, target_store bigint, code text, title text, kind text, value bigint, currency text, minimum bigint, maximum integer, active boolean, starts timestamp with time zone, expires timestamp with time zone, subtotal bigint, order_currency text) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.public_campaign_detail(target_store bigint, target_campaign bigint, market boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_campaign_detail(target_store bigint, target_campaign bigint, market boolean) TO scope_runtime;

GRANT SELECT ON TABLE merchants.merchants TO scope_runtime;

GRANT SELECT ON TABLE merchants.store_owners TO scope_runtime;

GRANT SELECT ON TABLE merchants.stores TO scope_runtime;

GRANT SELECT ON TABLE merchants.direct_stores TO scope_runtime;

GRANT SELECT ON TABLE merchants.published_stores TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.public_campaign_json(c promotions.public_campaigns) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.public_campaign_page(before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_campaign_page(before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.public_store_campaigns(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.public_store_campaigns(target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.redeem_order_coupon(target_store bigint, coupon_code text, target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.redemption_json(r promotions.order_redemptions) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.release_order_coupon(target_order bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.set_store_coupon_active(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, next_active boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.set_store_coupon_active(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, next_active boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.set_store_coupon_schedule(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, starts_at timestamp with time zone, expires_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.set_store_coupon_schedule(subject uuid, target_store bigint, coupon_id bigint, expected_revision bigint, starts_at timestamp with time zone, expires_at timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.store_campaigns(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.store_campaigns(subject uuid, target_store bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.update_store_campaign(subject uuid, target_store bigint, target bigint, expected bigint, is_enabled boolean, opt_in boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION promotions.valid_coupon_terms(code text, title text, kind text, value bigint, currency text, minimum bigint, maximum integer, starts timestamp with time zone, expires timestamp with time zone) FROM PUBLIC;

REVOKE ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.validate_store_coupon(target_store bigint, coupon_code text, subtotal_minor bigint, order_currency text) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.accept_quote(subject uuid, target_request_id bigint, expected_revision bigint, target_quote_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.act_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint, action text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.act_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint, action text, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.attach_destination(subject uuid, target bigint, expected_revision bigint, selection jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.attach_destination(subject uuid, target bigint, expected_revision bigint, selection jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.begin_purchase(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.begin_purchase(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.cancel_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.cancel_group_item(subject uuid, key uuid, target bigint, request bigint, expected_group bigint, expected_item bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.cancel_request(subject uuid, request_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.cancel_request(subject uuid, request_id bigint, expected_revision bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.captain_group_item_details(subject uuid, target bigint, request bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.captain_group_item_details(subject uuid, target bigint, request bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.capture_destination(subject uuid, target bigint, selection jsonb, from_revision bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.confirm_group_delivery(subject uuid, key uuid, target bigint, request bigint, expected_item bigint, proof text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.confirm_group_delivery(subject uuid, key uuid, target bigint, request bigint, expected_item bigint, proof text) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.confirm_legacy_delivery(subject uuid, key uuid, target bigint, expected bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.create_group(subject uuid, key uuid, captain bigint, vehicle bigint, selection_rev bigint, identity_rev bigint, requests jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.create_group(subject uuid, key uuid, captain bigint, vehicle bigint, selection_rev bigint, identity_rev bigint, requests jsonb) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.create_request(subject uuid, target_product_url text, target_options text, target_quantity bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.create_request_for_site(subject uuid, k uuid, u text, opts text, qty bigint, dest jsonb, site bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.create_request_for_site(subject uuid, k uuid, u text, opts text, qty bigint, dest jsonb, site bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.create_request_once(subject uuid, target_key uuid, target_product_url text, target_options text, target_quantity bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.create_request_with_destination(subject uuid, target_key uuid, target_url text, target_options text, target_quantity bigint, selection jsonb) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.customer_group_deliveries(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.customer_group_deliveries(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.customer_request_with_destination_by_key(subject uuid, target_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.customer_request_with_destination_by_key(subject uuid, target_key uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.finance_custody_evidence(target_event bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.has_grant(subject uuid, required_capability text) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.issue_quote(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.issue_quote_with_estimate(subject uuid, target_request_id bigint, expected_revision bigint, quote_revision bigint, curr text, product_minor bigint, international_ship_minor bigint, duties_fees_minor bigint, local_delivery_minor bigint, expires_at timestamp with time zone, estimated_delivery_at timestamp with time zone) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_customer_requests_with_destination(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_customer_requests_with_destination(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_group_candidates(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_group_candidates(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_group_hub_items(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_group_hub_items(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_group_ready_requests(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_group_ready_requests(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_groups(subject uuid, audience text, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_groups(subject uuid, audience text, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_hub_requests(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_hub_requests(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_legacy_groups(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_legacy_groups(subject uuid) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_operator_requests(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_operator_requests(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.list_sites(subject uuid, include_inactive boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.list_sites(subject uuid, include_inactive boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.lock_group_actor(subject uuid, capability text) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.lock_hub_actor(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.lock_site_publisher(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.operator_purchase(subject uuid, target_request_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.operator_purchase(subject uuid, target_request_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.record_hub_receipt(subject uuid, target_request_id bigint, expected_revision bigint, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.record_hub_receipt(subject uuid, target_request_id bigint, expected_revision bigint, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.record_purchase_outcome(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid, outcome text, ext_ref text, diag text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.record_purchase_outcome(subject uuid, target_request_id bigint, expected_revision bigint, target_command_id uuid, outcome text, ext_ref text, diag text) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.request_site_name(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.request_site_name(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.require_active_destination(target bigint) FROM PUBLIC;

REVOKE ALL ON FUNCTION shopping.resolve_legacy_group(subject uuid, key uuid, target bigint, expected bigint, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.resolve_legacy_group(subject uuid, key uuid, target bigint, expected bigint, note text) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.respond_group(subject uuid, key uuid, target bigint, expected bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.respond_group(subject uuid, key uuid, target bigint, expected bigint, action text) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.save_site(subject uuid, target bigint, key uuid, expected bigint, n text, d text, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION shopping.save_site(subject uuid, target bigint, key uuid, expected bigint, n text, d text, enabled boolean) TO scope_runtime;

REVOKE ALL ON FUNCTION shopping.site_operator(subject uuid) FROM PUBLIC;

REVOKE ALL ON FUNCTION support.actor(subject uuid, as_operator boolean) FROM PUBLIC;

REVOKE ALL ON FUNCTION support.add_note(subject uuid, target bigint, key uuid, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.add_note(subject uuid, target bigint, key uuid, message text) TO scope_runtime;

REVOKE ALL ON FUNCTION support.case_json(c support.cases) FROM PUBLIC;

REVOKE ALL ON FUNCTION support.contact_delivery_arrival(subject uuid, target bigint, key uuid, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.contact_delivery_arrival(subject uuid, target bigint, key uuid, message text) TO scope_runtime;

REVOKE ALL ON FUNCTION support.create_case(subject uuid, target_order bigint, key uuid, title text, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.create_case(subject uuid, target_order bigint, key uuid, title text, message text) TO scope_runtime;

REVOKE ALL ON FUNCTION support.escalate(subject uuid, target bigint, key uuid, explanation text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.escalate(subject uuid, target bigint, key uuid, explanation text) TO scope_runtime;

REVOKE ALL ON FUNCTION support.escalation_json(e support.escalations) FROM PUBLIC;

REVOKE ALL ON FUNCTION support.list_cases(subject uuid, as_operator boolean, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.list_cases(subject uuid, as_operator boolean, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION support.note_json(n support.internal_notes) FROM PUBLIC;

REVOKE ALL ON FUNCTION support.notification_history(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.notification_history(subject uuid, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION support.notify_reply() FROM PUBLIC;

REVOKE ALL ON FUNCTION support.notify_resolution() FROM PUBLIC;

REVOKE ALL ON FUNCTION support.operator_order_queue(subject uuid, before_id bigint, target_order bigint, filter_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.operator_order_queue(subject uuid, before_id bigint, target_order bigint, filter_state text) TO scope_runtime;

REVOKE ALL ON FUNCTION support.operator_queue(subject uuid, before_id bigint, filter_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.operator_queue(subject uuid, before_id bigint, filter_state text) TO scope_runtime;

REVOKE ALL ON FUNCTION support.read_case(subject uuid, as_operator boolean, target bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_case(subject uuid, as_operator boolean, target bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION support.read_escalation(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_escalation(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION support.read_notes(subject uuid, target bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_notes(subject uuid, target bigint, before_id bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION support.read_notification(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_notification(subject uuid, target bigint) TO scope_runtime;

REVOKE ALL ON FUNCTION support.reply(subject uuid, as_operator boolean, target bigint, key uuid, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.reply(subject uuid, as_operator boolean, target bigint, key uuid, message text) TO scope_runtime;

REVOKE ALL ON FUNCTION support.resolve(subject uuid, target bigint, explanation text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.resolve(subject uuid, target bigint, explanation text) TO scope_runtime;

REVOKE ALL ON FUNCTION support.unread_notifications(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.unread_notifications(subject uuid, before_id bigint) TO scope_runtime;

GRANT SELECT ON TABLE identity.identity_links TO scope_runtime;

GRANT SELECT ON TABLE identity.store_access_grants TO scope_runtime;

GRANT SELECT ON TABLE catalog.owner_items TO scope_runtime;

GRANT SELECT ON TABLE catalog.public_store_items TO scope_runtime;

GRANT SELECT ON TABLE commerce.customer_order_items TO scope_runtime;

GRANT SELECT ON TABLE commerce.customer_orders TO scope_runtime;

GRANT SELECT ON TABLE commerce.operator_order_items TO scope_runtime;

GRANT SELECT ON TABLE commerce.operator_order_monitor TO scope_runtime;

GRANT SELECT ON TABLE commerce.store_order_items TO scope_runtime;

GRANT SELECT ON TABLE commerce.store_orders TO scope_runtime;

GRANT SELECT ON TABLE finance.customer_wallets TO scope_runtime;

GRANT SELECT ON TABLE finance.entry_summaries TO scope_runtime;

GRANT SELECT ON TABLE finance.merchant_wallets TO scope_runtime;

GRANT SELECT ON TABLE finance.operator_accounts TO scope_runtime;

GRANT SELECT ON TABLE finance.operator_store_commissions TO scope_runtime;

GRANT SELECT ON TABLE finance.operator_unsettled_orders TO scope_runtime;

GRANT SELECT ON TABLE fulfillment.captain_availability TO scope_runtime;

GRANT SELECT ON TABLE fulfillment.captain_tasks TO scope_runtime;

GRANT SELECT ON TABLE fulfillment.captain_board TO scope_runtime;

GRANT SELECT ON TABLE fulfillment.captain_completed_missions TO scope_runtime;

GRANT SELECT ON TABLE fulfillment.store_captains TO scope_runtime;

GRANT SELECT ON TABLE geography.active_service_areas TO scope_runtime;

GRANT SELECT,INSERT,UPDATE ON TABLE geography.city_operating_hours TO scope_runtime;

GRANT SELECT ON TABLE geography.customer_saved_addresses TO scope_runtime;

GRANT SELECT ON TABLE geography.operator_service_areas TO scope_runtime;

GRANT SELECT ON TABLE geography.public_city_operating_hours TO scope_runtime;

GRANT SELECT ON TABLE operators.operators TO scope_runtime;

GRANT SELECT ON TABLE identity.account_profiles TO scope_runtime;

GRANT SELECT ON TABLE merchants.owner_availability TO scope_runtime;

GRANT SELECT ON TABLE merchants.owner_drafts TO scope_runtime;

GRANT SELECT ON TABLE merchants.owner_store_publication_settings TO scope_runtime;

GRANT SELECT ON TABLE merchants.owner_marketplace_consent TO scope_runtime;

GRANT SELECT ON TABLE merchants.owner_store_discovery_locations TO scope_runtime;

GRANT SELECT ON TABLE merchants.public_store_discovery_locations TO scope_runtime;

GRANT SELECT ON TABLE merchants.public_store_publication_dates TO scope_runtime;

GRANT SELECT ON TABLE merchants.search_indexable_stores TO scope_runtime;

GRANT SELECT ON TABLE operators.captain_accounts TO scope_runtime;

GRANT SELECT ON TABLE operators.merchant_accounts TO scope_runtime;

GRANT SELECT ON TABLE operators.reviewable_stores TO scope_runtime;

GRANT SELECT ON TABLE operators.submitted_stores TO scope_runtime;
