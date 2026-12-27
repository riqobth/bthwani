-- +goose Up
CREATE TABLE catalog.product_categories (
    id bigint NOT NULL,
    name_ar text NOT NULL,
    name_en text NOT NULL,
    aliases text[] NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    parent_id bigint,
    sort_order integer DEFAULT 0 NOT NULL,
    icon text DEFAULT 'grid'::text NOT NULL,
    CONSTRAINT category_not_own_parent CHECK ((parent_id IS DISTINCT FROM id)),
    CONSTRAINT product_categories_aliases_check CHECK ((cardinality(aliases) <= 8)),
    CONSTRAINT product_categories_icon_check CHECK (((icon = ANY (ARRAY['grid'::text, 'shopping-bag'::text, 'shopping-cart'::text, 'coffee'::text, 'heart'::text, 'smartphone'::text, 'home'::text, 'droplet'::text, 'book'::text, 'package'::text, 'briefcase'::text, 'gift'::text, 'truck'::text, 'map'::text, 'plus-circle'::text, 'sun'::text, 'monitor'::text, 'shirt'::text, 'star'::text, 'tool'::text, 'layers'::text, 'music'::text, 'camera'::text, 'tag'::text])) OR (icon ~ '^image:[0-9a-f]{64}$'::text))),
    CONSTRAINT product_categories_name_ar_check CHECK (((char_length(name_ar) >= 1) AND (char_length(name_ar) <= 120))),
    CONSTRAINT product_categories_name_en_check CHECK ((char_length(name_en) <= 120)),
    CONSTRAINT product_categories_revision_check CHECK ((revision > 0)),
    CONSTRAINT product_categories_sort_order_check CHECK (((sort_order >= 0) AND (sort_order <= 10000)))
);

CREATE TABLE catalog.product_category_requests (
    id bigint NOT NULL,
    request_id uuid NOT NULL,
    store_id bigint NOT NULL,
    submitted_by uuid NOT NULL,
    name_ar text NOT NULL,
    parent_id bigint,
    state text DEFAULT 'pending'::text NOT NULL,
    category_id bigint,
    note text DEFAULT ''::text NOT NULL,
    reviewed_by uuid,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT product_category_requests_check CHECK ((((state = 'pending'::text) AND (reviewed_by IS NULL) AND (category_id IS NULL)) OR ((state = 'approved'::text) AND (reviewed_by IS NOT NULL) AND (category_id IS NOT NULL)) OR ((state = 'rejected'::text) AND (reviewed_by IS NOT NULL) AND (category_id IS NULL)))),
    CONSTRAINT product_category_requests_name_ar_check CHECK (((char_length(name_ar) >= 1) AND (char_length(name_ar) <= 120))),
    CONSTRAINT product_category_requests_note_check CHECK ((char_length(note) <= 500)),
    CONSTRAINT product_category_requests_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])))
);

CREATE TABLE catalog.bundle_publication_commands (
    store_id bigint NOT NULL,
    request_id uuid NOT NULL,
    recipe_id uuid NOT NULL,
    expected_revision integer NOT NULL,
    published boolean NOT NULL,
    resulting_revision integer NOT NULL,
    CONSTRAINT bundle_publication_commands_expected_revision_check CHECK ((expected_revision >= 0)),
    CONSTRAINT bundle_publication_commands_resulting_revision_check CHECK ((resulting_revision > 0))
);

CREATE TABLE catalog.bundle_publications (
    recipe_id uuid NOT NULL,
    store_id bigint NOT NULL,
    published boolean NOT NULL,
    revision integer NOT NULL,
    CONSTRAINT bundle_publications_revision_check CHECK ((revision > 0))
);

CREATE TABLE catalog.bundle_recipe_components (
    recipe_id uuid NOT NULL,
    store_id bigint NOT NULL,
    item_id bigint NOT NULL,
    quantity integer NOT NULL,
    CONSTRAINT bundle_recipe_components_quantity_check CHECK (((quantity >= 1) AND (quantity <= 10000)))
);

CREATE TABLE catalog.bundle_recipes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    store_id bigint NOT NULL,
    request_id uuid NOT NULL,
    name text NOT NULL,
    CONSTRAINT bundle_recipes_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 120) AND (name = btrim(name)) AND (name !~ '[[:cntrl:]]'::text))),
    CONSTRAINT bundle_recipes_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE catalog.catalogue_proposals (
    id bigint NOT NULL,
    store_id bigint NOT NULL,
    request_id uuid NOT NULL,
    submitted_by uuid NOT NULL,
    scope text NOT NULL,
    title text NOT NULL,
    brand text NOT NULL,
    label text NOT NULL,
    attributes jsonb NOT NULL,
    gtin text NOT NULL,
    state text DEFAULT 'pending'::text NOT NULL,
    variant_id bigint,
    promotion_product_id bigint,
    promotion_snapshot jsonb,
    consent_at timestamp with time zone,
    decision text,
    note text DEFAULT ''::text NOT NULL,
    reviewed_by uuid,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    reviewed_at timestamp with time zone,
    category_id bigint,
    CONSTRAINT catalogue_proposals_attributes_check CHECK ((jsonb_typeof(attributes) = 'object'::text)),
    CONSTRAINT catalogue_proposals_brand_check CHECK ((char_length(brand) <= 120)),
    CONSTRAINT catalogue_proposals_check CHECK ((((promotion_product_id IS NULL) AND (promotion_snapshot IS NULL) AND (consent_at IS NULL)) OR ((scope = 'shared'::text) AND (promotion_product_id IS NOT NULL) AND (promotion_snapshot IS NOT NULL) AND (consent_at IS NOT NULL)))),
    CONSTRAINT catalogue_proposals_check1 CHECK ((((state = 'pending'::text) AND (decision IS NULL) AND (reviewed_by IS NULL) AND (reviewed_at IS NULL) AND (variant_id IS NULL)) OR ((state = 'approved'::text) AND (decision = ANY (ARRAY['create'::text, 'link'::text])) AND (reviewed_by IS NOT NULL) AND (reviewed_at IS NOT NULL) AND (variant_id IS NOT NULL)) OR ((state = 'rejected'::text) AND (decision = 'reject'::text) AND (reviewed_by IS NOT NULL) AND (reviewed_at IS NOT NULL) AND (variant_id IS NULL)))),
    CONSTRAINT catalogue_proposals_decision_check CHECK ((decision = ANY (ARRAY['create'::text, 'link'::text, 'reject'::text]))),
    CONSTRAINT catalogue_proposals_gtin_check CHECK (((gtin = ''::text) OR catalog.valid_gtin(gtin))),
    CONSTRAINT catalogue_proposals_label_check CHECK (((char_length(label) >= 1) AND (char_length(label) <= 120))),
    CONSTRAINT catalogue_proposals_scope_check CHECK ((scope = ANY (ARRAY['shared'::text, 'store'::text]))),
    CONSTRAINT catalogue_proposals_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text]))),
    CONSTRAINT catalogue_proposals_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120)))
);

CREATE TABLE catalog.products (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    store_id bigint NOT NULL,
    title text,
    shared_variant_id bigint,
    CONSTRAINT product_identity_scope CHECK (((title IS NULL) <> (shared_variant_id IS NULL))),
    CONSTRAINT products_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120)))
);

CREATE TABLE catalog.shared_products (
    id bigint NOT NULL,
    title text NOT NULL,
    brand text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    scope_store_id bigint,
    category_id bigint,
    CONSTRAINT shared_products_brand_check CHECK (((char_length(brand) <= 120) AND (brand = btrim(brand)))),
    CONSTRAINT shared_products_revision_check CHECK ((revision > 0)),
    CONSTRAINT shared_products_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120) AND (title = btrim(title))))
);

CREATE TABLE catalog.shared_variants (
    id bigint NOT NULL,
    product_id bigint NOT NULL,
    label text NOT NULL,
    attributes jsonb DEFAULT '{}'::jsonb NOT NULL,
    gtin text,
    scope_store_id bigint,
    CONSTRAINT shared_variants_attributes_check CHECK (((jsonb_typeof(attributes) = 'object'::text) AND (octet_length((attributes)::text) <= 2048))),
    CONSTRAINT shared_variants_gtin_check CHECK (((gtin IS NULL) OR catalog.valid_gtin(gtin))),
    CONSTRAINT shared_variants_label_check CHECK (((char_length(label) >= 1) AND (char_length(label) <= 120) AND (label = btrim(label))))
);

CREATE TABLE catalog.sku_gtins (
    sku_id uuid NOT NULL,
    store_id bigint NOT NULL,
    gtin text NOT NULL,
    CONSTRAINT sku_gtins_gtin_check CHECK (catalog.valid_gtin(gtin))
);

CREATE TABLE catalog.store_skus (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    variant_id uuid NOT NULL,
    store_id bigint NOT NULL
);

CREATE TABLE catalog.variants (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    product_id uuid NOT NULL,
    store_id bigint NOT NULL
);

CREATE TABLE catalog.offer_import_jobs (
    id uuid NOT NULL,
    store_id bigint NOT NULL,
    created_by uuid NOT NULL,
    commands jsonb NOT NULL,
    next_index integer DEFAULT 0 NOT NULL,
    rejection integer,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    closed_at timestamp with time zone,
    receipts jsonb DEFAULT '[]'::jsonb NOT NULL,
    CONSTRAINT offer_import_jobs_check CHECK (((next_index >= 0) AND (next_index <= jsonb_array_length(commands)))),
    CONSTRAINT offer_import_jobs_commands_check CHECK (((jsonb_typeof(commands) = 'array'::text) AND ((jsonb_array_length(commands) >= 1) AND (jsonb_array_length(commands) <= 100)))),
    CONSTRAINT offer_import_jobs_receipts_check CHECK ((jsonb_typeof(receipts) = 'array'::text)),
    CONSTRAINT offer_import_jobs_rejection_check CHECK (((rejection IS NULL) OR (rejection = ANY (ARRAY[400, 404, 409]))))
);

CREATE TABLE catalog.store_items (
    id bigint NOT NULL,
    store_id bigint NOT NULL,
    request_id uuid NOT NULL,
    unit text NOT NULL,
    price_minor bigint NOT NULL,
    currency text NOT NULL,
    available boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    sku_id uuid NOT NULL,
    stock_id uuid NOT NULL,
    CONSTRAINT store_items_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT store_items_id_check CHECK (((id >= 1) AND (id <= '9007199254740991'::bigint))),
    CONSTRAINT store_items_price_minor_check CHECK (((price_minor >= 0) AND (price_minor <= '9007199254740991'::bigint))),
    CONSTRAINT store_items_revision_check CHECK ((revision > 0)),
    CONSTRAINT store_items_unit_check CHECK (((char_length(unit) >= 1) AND (char_length(unit) <= 40)))
);

CREATE TABLE catalog.private_offer_intents (
    offer_id bigint NOT NULL,
    title text NOT NULL,
    unit text NOT NULL,
    price_minor bigint NOT NULL,
    currency text NOT NULL,
    stock_qty integer NOT NULL,
    available boolean NOT NULL,
    creation_scope text DEFAULT 'private'::text NOT NULL,
    CONSTRAINT private_offer_intents_creation_scope_check CHECK ((creation_scope = ANY (ARRAY['private'::text, 'shared'::text]))),
    CONSTRAINT private_offer_intents_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT private_offer_intents_price_minor_check CHECK (((price_minor >= 0) AND (price_minor <= '9007199254740991'::bigint))),
    CONSTRAINT private_offer_intents_stock_qty_check CHECK ((stock_qty >= 0)),
    CONSTRAINT private_offer_intents_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120))),
    CONSTRAINT private_offer_intents_unit_check CHECK (((char_length(unit) >= 1) AND (char_length(unit) <= 40)))
);

CREATE TABLE catalog.private_sku_image_events (
    id bigint NOT NULL,
    store_id bigint NOT NULL,
    item_id bigint NOT NULL,
    actor uuid NOT NULL,
    digest text NOT NULL,
    rights_reference text NOT NULL,
    rights_confirmed boolean NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE catalog.product_category_creations (
    request_id uuid NOT NULL,
    actor uuid NOT NULL,
    payload jsonb NOT NULL,
    receipt jsonb NOT NULL
);

CREATE TABLE catalog.product_category_events (
    id bigint NOT NULL,
    category_id bigint NOT NULL,
    actor uuid NOT NULL,
    previous jsonb,
    current_value jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE catalog.product_category_terms (
    term text NOT NULL,
    category_id bigint NOT NULL
);

CREATE TABLE catalog.shared_catalogue_events (
    id bigint NOT NULL,
    product_id bigint NOT NULL,
    actor uuid NOT NULL,
    action text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    details jsonb NOT NULL
);

CREATE TABLE catalog.shared_catalogue_offer_intents (
    offer_id bigint NOT NULL,
    variant_id bigint NOT NULL,
    unit text NOT NULL,
    price_minor bigint NOT NULL,
    currency text NOT NULL,
    stock_qty integer NOT NULL,
    available boolean NOT NULL
);

CREATE TABLE catalog.shared_offer_intents (
    offer_id bigint NOT NULL,
    source_item_id bigint NOT NULL,
    source_revision bigint NOT NULL,
    price_minor bigint NOT NULL,
    currency text NOT NULL,
    available boolean NOT NULL,
    CONSTRAINT shared_offer_intents_check CHECK ((source_item_id <> offer_id)),
    CONSTRAINT shared_offer_intents_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT shared_offer_intents_price_minor_check CHECK (((price_minor >= 0) AND (price_minor <= '9007199254740991'::bigint))),
    CONSTRAINT shared_offer_intents_source_revision_check CHECK ((source_revision > 0))
);

CREATE TABLE catalog.shared_product_creations (
    request_id uuid NOT NULL,
    actor uuid NOT NULL,
    payload jsonb NOT NULL,
    receipt jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE catalog.shared_variant_images (
    variant_id bigint NOT NULL,
    content bytea,
    digest text,
    CONSTRAINT shared_variant_images_check CHECK ((((content IS NULL) AND (digest IS NULL)) OR ((content IS NOT NULL) AND (digest IS NOT NULL) AND ((octet_length(content) >= 16) AND (octet_length(content) <= 2097152)) AND (SUBSTRING(content FROM 1 FOR 3) = decode('ffd8ff'::text, 'hex'::text)) AND (digest = encode(sha256(content), 'hex'::text)))))
);

CREATE TABLE catalog.sku_images (
    sku_id uuid NOT NULL,
    store_id bigint NOT NULL,
    content bytea NOT NULL,
    digest text NOT NULL,
    CONSTRAINT sku_images_check CHECK ((digest = encode(sha256(content), 'hex'::text))),
    CONSTRAINT sku_images_content_check CHECK (((octet_length(content) >= 16) AND (octet_length(content) <= 2097152) AND (SUBSTRING(content FROM 1 FOR 3) = decode('ffd8ff'::text, 'hex'::text))))
);

CREATE TABLE catalog.variable_offer_terms (
    item_id bigint NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT variable_offer_terms_revision_check CHECK ((revision > 0))
);

CREATE TABLE catalog.variable_offer_update_receipts (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    item_id bigint NOT NULL,
    expected_revision bigint NOT NULL,
    kind text NOT NULL,
    rate_minor bigint NOT NULL,
    currency text NOT NULL,
    available boolean NOT NULL,
    result_revision bigint NOT NULL,
    CONSTRAINT variable_offer_update_receipts_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT variable_offer_update_receipts_expected_revision_check CHECK ((expected_revision > 0)),
    CONSTRAINT variable_offer_update_receipts_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text]))),
    CONSTRAINT variable_offer_update_receipts_rate_minor_check CHECK (((rate_minor >= 0) AND (rate_minor <= '9007199254740991'::bigint))),
    CONSTRAINT variable_offer_update_receipts_result_revision_check CHECK ((result_revision > 0))
);

ALTER TABLE catalog.catalogue_proposals ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.catalogue_proposals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE catalog.private_sku_image_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.private_sku_image_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE catalog.product_categories ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.product_categories_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE catalog.product_category_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.product_category_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE catalog.product_category_requests ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.product_category_requests_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE catalog.shared_catalogue_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.shared_catalogue_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE catalog.shared_products ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.shared_products_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE catalog.shared_variants ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.shared_variants_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
