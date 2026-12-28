-- +goose Up
ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES identity.people(id);

ALTER TABLE ONLY support.escalations
    ADD CONSTRAINT escalations_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.escalations
    ADD CONSTRAINT escalations_case_id_fkey FOREIGN KEY (case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY support.internal_notes
    ADD CONSTRAINT internal_notes_case_id_fkey FOREIGN KEY (case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY support.internal_notes
    ADD CONSTRAINT internal_notes_operator_id_fkey FOREIGN KEY (operator_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.messages
    ADD CONSTRAINT messages_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.messages
    ADD CONSTRAINT messages_case_id_fkey FOREIGN KEY (case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_case_id_fkey FOREIGN KEY (case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_message_id_fkey FOREIGN KEY (message_id) REFERENCES support.messages(id);
