-- +goose Up

CREATE SEQUENCE catalog.item_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;



CREATE TABLE catalog.store_skus (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    variant_id bigint NOT NULL,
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
