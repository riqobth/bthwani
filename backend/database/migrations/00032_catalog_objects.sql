-- +goose Up
CREATE VIEW catalog.public_store_items_all AS
 SELECT i.id,
    i.store_id,
    p.title,
    i.unit,
    i.price_minor,
    i.currency,
    (((s.available_qty)::numeric - COALESCE(( SELECT sum((b.quantity)::bigint) AS sum
           FROM (inventory.stock_lot_balances b
             JOIN inventory.stock_lots l ON ((l.id = b.lot_id)))
          WHERE ((b.stock_id = s.id) AND (l.expires_on < (timezone('Asia/Aden'::text, statement_timestamp()))::date))), (0)::numeric)))::integer AS stock_qty
   FROM (((((((catalog.store_items i
     JOIN catalog.store_skus k ON (((k.id = i.sku_id) AND (k.store_id = i.store_id))))
     JOIN catalog.variants v ON (((v.id = k.variant_id) AND (v.store_id = k.store_id))))
     JOIN catalog.effective_products p ON (((p.id = v.product_id) AND (p.store_id = v.store_id))))
     JOIN inventory.stock s ON ((s.id = i.stock_id)))
     JOIN merchants.store_drafts d ON (((d.store_id = i.store_id) AND (d.stage = 'published'::text))))
     JOIN merchants.store_owners o ON ((o.store_id = i.store_id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
  WHERE ((i.available = true) AND ((((s.available_qty)::numeric - COALESCE(( SELECT sum((b.quantity)::bigint) AS sum
           FROM (inventory.stock_lot_balances b
             JOIN inventory.stock_lots l ON ((l.id = b.lot_id)))
          WHERE ((b.stock_id = s.id) AND (l.expires_on < (timezone('Asia/Aden'::text, statement_timestamp()))::date))), (0)::numeric)))::integer > 0));

CREATE VIEW catalog.public_store_items AS
 SELECT o.id,
    o.store_id,
    o.title,
    o.unit,
    o.price_minor,
    o.currency,
    o.stock_qty
   FROM (catalog.public_store_items_all o
     JOIN catalog.store_items i ON ((i.id = o.id)))
  WHERE (NOT (EXISTS ( SELECT
           FROM inventory.variable_sale_units v
          WHERE (v.stock_id = i.stock_id))));

CREATE TABLE catalog.shared_catalogue_events (
    id bigint NOT NULL,
    product_id bigint NOT NULL,
    actor uuid NOT NULL,
    action text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    details jsonb NOT NULL
);

ALTER TABLE catalog.shared_catalogue_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.shared_catalogue_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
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

ALTER TABLE catalog.shared_products ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.shared_products_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE catalog.shared_variant_images (
    variant_id bigint NOT NULL,
    content bytea,
    digest text,
    CONSTRAINT shared_variant_images_check CHECK ((((content IS NULL) AND (digest IS NULL)) OR ((content IS NOT NULL) AND (digest IS NOT NULL) AND ((octet_length(content) >= 16) AND (octet_length(content) <= 2097152)) AND (SUBSTRING(content FROM 1 FOR 3) = decode('ffd8ff'::text, 'hex'::text)) AND (digest = encode(sha256(content), 'hex'::text)))))
);

ALTER TABLE catalog.shared_variants ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.shared_variants_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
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
