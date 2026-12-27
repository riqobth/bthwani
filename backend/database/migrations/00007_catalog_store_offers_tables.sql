-- +goose Up

CREATE TABLE catalog.products (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    store_id bigint NOT NULL,
    title text,
    shared_variant_id bigint,
    CONSTRAINT product_identity_scope CHECK (((title IS NULL) <> (shared_variant_id IS NULL))),
    CONSTRAINT products_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120)))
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
