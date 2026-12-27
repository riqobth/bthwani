-- +goose Up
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

ALTER TABLE catalog.catalogue_proposals ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.catalogue_proposals_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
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

CREATE VIEW catalog.effective_products AS
 SELECT p.id,
    p.store_id,
    COALESCE(p.title, ((s.title || ' · '::text) || v.label)) AS title,
    p.shared_variant_id
   FROM ((catalog.products p
     LEFT JOIN catalog.shared_variants v ON ((v.id = p.shared_variant_id)))
     LEFT JOIN catalog.shared_products s ON ((s.id = v.product_id)));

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

CREATE VIEW catalog.effective_sku_gtins AS
 SELECT sku_gtins.sku_id,
    sku_gtins.store_id,
    sku_gtins.gtin
   FROM catalog.sku_gtins
UNION ALL
 SELECT k.id AS sku_id,
    k.store_id,
    sv.gtin
   FROM (((catalog.store_skus k
     JOIN catalog.variants v ON (((v.id = k.variant_id) AND (v.store_id = k.store_id))))
     JOIN catalog.products p ON (((p.id = v.product_id) AND (p.store_id = v.store_id))))
     JOIN catalog.shared_variants sv ON ((sv.id = p.shared_variant_id)))
  WHERE (sv.gtin IS NOT NULL);

CREATE SEQUENCE catalog.item_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE TABLE catalog.offer_import_jobs (
    id uuid NOT NULL,
    store_id bigint NOT NULL,
    created_by uuid NOT NULL,
    commands jsonb NOT NULL,
    next_index integer DEFAULT 0 NOT NULL,
    rejection integer,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    closed_at timestamp with time zone,
    CONSTRAINT offer_import_jobs_check CHECK (((next_index >= 0) AND (next_index <= jsonb_array_length(commands)))),
    CONSTRAINT offer_import_jobs_commands_check CHECK (((jsonb_typeof(commands) = 'array'::text) AND ((jsonb_array_length(commands) >= 1) AND (jsonb_array_length(commands) <= 100)))),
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
