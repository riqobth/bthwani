-- +goose Up
ALTER TABLE ONLY content.banner_image_history
    ADD CONSTRAINT banner_image_history_pkey PRIMARY KEY (banner_id, banner_revision);

ALTER TABLE ONLY content.banners
    ADD CONSTRAINT banners_pkey PRIMARY KEY (id);

ALTER TABLE ONLY content.category_icons
    ADD CONSTRAINT category_icons_pkey PRIMARY KEY (digest);

CREATE INDEX banners_published_idx ON content.banners USING btree (sort_order, id DESC) WHERE (status = 'published'::text);
