-- +goose Up
ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_hold_entry_id_fkey FOREIGN KEY (hold_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY finance.order_tender_splits
    ADD CONSTRAINT order_tender_splits_order_id_fkey FOREIGN KEY (order_id) REFERENCES finance.order_tenders(order_id);

ALTER TABLE ONLY finance.order_tenders
    ADD CONSTRAINT order_tenders_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);
