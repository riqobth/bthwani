-- +goose Up
ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_hold_entry_id_fkey FOREIGN KEY (hold_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.return_inspections(order_id, item_id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_refund_entry_id_fkey FOREIGN KEY (refund_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_settlement_entry_id_fkey FOREIGN KEY (settlement_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_hold_entry_id_fkey FOREIGN KEY (hold_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.return_inspections(order_id, item_id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_refund_entry_id_fkey FOREIGN KEY (refund_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_settlement_entry_id_fkey FOREIGN KEY (settlement_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.return_evidence_attestations
    ADD CONSTRAINT return_evidence_attestations_attested_by_fkey FOREIGN KEY (attested_by) REFERENCES operators.operators(id);

ALTER TABLE ONLY finance.return_evidence_attestations
    ADD CONSTRAINT return_evidence_attestations_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.return_inspections(order_id, item_id);

ALTER TABLE ONLY finance.synthetic_refund_approvers
    ADD CONSTRAINT synthetic_refund_approvers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);
