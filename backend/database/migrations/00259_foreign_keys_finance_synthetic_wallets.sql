-- +goose Up
ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_provider_wallet_ref_fkey FOREIGN KEY (provider, wallet_ref) REFERENCES finance.synthetic_wallet_bindings(provider, wallet_ref);

ALTER TABLE ONLY finance.synthetic_wallet_bindings
    ADD CONSTRAINT synthetic_wallet_bindings_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_wallet_bindings
    ADD CONSTRAINT synthetic_wallet_bindings_merchant_id_person_id_fkey FOREIGN KEY (merchant_id, person_id) REFERENCES merchants.merchants(id, person_id);

ALTER TABLE ONLY finance.synthetic_wallet_versions
    ADD CONSTRAINT synthetic_wallet_versions_binding_fkey FOREIGN KEY (provider, wallet_ref) REFERENCES finance.synthetic_wallet_bindings(provider, wallet_ref);

ALTER TABLE ONLY finance.synthetic_wallet_versions
    ADD CONSTRAINT synthetic_wallet_versions_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_wallet_change_decisions(request_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_decisions
    ADD CONSTRAINT synthetic_wallet_change_decisions_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_wallet_change_requests(request_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_decisions
    ADD CONSTRAINT synthetic_wallet_change_decisions_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_wallet_change_requests
    ADD CONSTRAINT synthetic_wallet_change_requests_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_wallet_change_requests
    ADD CONSTRAINT synthetic_wallet_change_requests_merchant_id_person_id_fkey FOREIGN KEY (merchant_id, person_id) REFERENCES merchants.merchants(id, person_id);

ALTER TABLE ONLY finance.synthetic_wallet_reviewers
    ADD CONSTRAINT synthetic_wallet_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);
