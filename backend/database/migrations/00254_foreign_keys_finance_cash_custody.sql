-- +goose Up
ALTER TABLE ONLY finance.captain_coverage_totals
    ADD CONSTRAINT captain_coverage_totals_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_collect_entry_id_fkey FOREIGN KEY (collect_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_handed_over_by_fkey FOREIGN KEY (handed_over_by) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_handover_entry_id_fkey FOREIGN KEY (handover_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY finance.cod_reservations
    ADD CONSTRAINT cod_reservations_account_id_fkey FOREIGN KEY (account_id) REFERENCES finance.accounts(id);

ALTER TABLE ONLY finance.cod_reservations
    ADD CONSTRAINT cod_reservations_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.cod_reservations
    ADD CONSTRAINT cod_reservations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY finance.cod_source_allocations
    ADD CONSTRAINT cod_source_allocations_order_id_assignment_revision_fkey FOREIGN KEY (order_id, assignment_revision) REFERENCES finance.cod_reservations(order_id, assignment_revision);
