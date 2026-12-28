-- +goose Up
ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_coupon_id_key UNIQUE (coupon_id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_pkey PRIMARY KEY (id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_pkey PRIMARY KEY (id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_store_id_code_key UNIQUE (store_id, code);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_pkey PRIMARY KEY (order_id);

CREATE INDEX campaigns_store_idx ON promotions.campaigns USING btree (store_id, id DESC);

CREATE INDEX coupons_store_idx ON promotions.coupons USING btree (store_id, id DESC);

CREATE INDEX order_redemptions_coupon_idx ON promotions.order_redemptions USING btree (coupon_id, redeemed_at DESC);
