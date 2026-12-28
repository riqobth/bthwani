-- +goose Up
ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES promotions.coupons(id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES promotions.coupons(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);
