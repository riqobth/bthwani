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
