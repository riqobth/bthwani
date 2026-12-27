-- +goose Up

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

ALTER TABLE catalog.catalogue_proposals ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.catalogue_proposals_id_seq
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
