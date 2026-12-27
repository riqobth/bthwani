-- +goose Up
CREATE TABLE discovery.store_reviews (
    id bigint NOT NULL,
    order_id bigint NOT NULL,
    body text NOT NULL,
    state text DEFAULT 'pending'::text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    decided_at timestamp with time zone,
    decided_by bigint,
    decision_note text,
    CONSTRAINT store_reviews_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 500) AND (body = btrim(body)) AND (body !~ '[[:cntrl:]]'::text))),
    CONSTRAINT store_reviews_check CHECK ((((state = 'pending'::text) AND (decided_at IS NULL) AND (decided_by IS NULL) AND (decision_note IS NULL)) OR ((state <> 'pending'::text) AND (decided_at IS NOT NULL) AND (decided_by IS NOT NULL) AND (decision_note IS NOT NULL)))),
    CONSTRAINT store_reviews_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'published'::text, 'rejected'::text])))
);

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
