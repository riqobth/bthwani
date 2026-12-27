-- +goose Up
CREATE TABLE discovery.offer_favorites (
    customer_id bigint NOT NULL,
    item_id bigint NOT NULL,
    saved_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE discovery.store_favorites (
    customer_id bigint NOT NULL,
    store_id bigint NOT NULL,
    saved_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE discovery.store_ratings (
    order_id bigint NOT NULL,
    store_id bigint NOT NULL,
    customer_id bigint NOT NULL,
    score integer NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT store_ratings_score_check CHECK (((score >= 1) AND (score <= 5)))
);

ALTER TABLE discovery.store_reviews ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME discovery.store_reviews_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
