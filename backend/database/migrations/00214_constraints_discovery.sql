-- +goose Up
ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_pkey PRIMARY KEY (customer_id, item_id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_pkey PRIMARY KEY (customer_id, store_id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_pkey PRIMARY KEY (id);

CREATE INDEX store_ratings_store_idx ON discovery.store_ratings USING btree (store_id);

CREATE INDEX store_reviews_pending_idx ON discovery.store_reviews USING btree (id DESC) WHERE (state = 'pending'::text);

CREATE INDEX store_reviews_published_idx ON discovery.store_reviews USING btree (id DESC) WHERE (state = 'published'::text);
