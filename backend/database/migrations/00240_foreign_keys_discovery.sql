-- +goose Up
ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_decided_by_fkey FOREIGN KEY (decided_by) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_order_id_fkey FOREIGN KEY (order_id) REFERENCES discovery.store_ratings(order_id);
