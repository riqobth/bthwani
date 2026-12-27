-- +goose Up
CREATE VIEW catalog.owner_items AS
 SELECT o.provider_subject,
    o.id,
    o.store_id,
    o.title,
    o.unit,
    o.price_minor,
    o.currency,
    o.stock_qty,
    o.available,
    o.revision,
    o.shared_variant_id
   FROM (catalog.owner_items_all o
     JOIN catalog.store_items i ON ((i.id = o.id)))
  WHERE (NOT (EXISTS ( SELECT
           FROM inventory.variable_sale_units v
          WHERE (v.stock_id = i.stock_id))));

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

CREATE TABLE catalog.product_category_terms (
    term text NOT NULL,
    category_id bigint NOT NULL
);
