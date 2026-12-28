-- +goose Up
ALTER TABLE ONLY finance.synthetic_captain_wallet_bindings
    ADD CONSTRAINT synthetic_captain_wallet_bind_provider_wallet_ref_person_i_fkey FOREIGN KEY (provider, wallet_ref, person_id) REFERENCES finance.synthetic_wallet_owners(provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_bindings
    ADD CONSTRAINT synthetic_captain_wallet_bindings_person_id_fkey FOREIGN KEY (person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_change_decisions
    ADD CONSTRAINT synthetic_captain_wallet_change_decisio_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_change_decisions
    ADD CONSTRAINT synthetic_captain_wallet_change_decisions_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_captain_wallet_change_requests(request_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_change_requests
    ADD CONSTRAINT synthetic_captain_wallet_change_requests_person_id_fkey FOREIGN KEY (person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_versions
    ADD CONSTRAINT synthetic_captain_wallet_vers_provider_wallet_ref_person_i_fkey FOREIGN KEY (provider, wallet_ref, person_id) REFERENCES finance.synthetic_captain_wallet_bindings(provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_versions
    ADD CONSTRAINT synthetic_captain_wallet_versions_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_captain_wallet_change_decisions(request_id);

ALTER TABLE ONLY finance.synthetic_customer_wallet_bindings
    ADD CONSTRAINT synthetic_customer_wallet_bin_provider_wallet_ref_person_i_fkey FOREIGN KEY (provider, wallet_ref, person_id) REFERENCES finance.synthetic_wallet_owners(provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_customer_wallet_bindings
    ADD CONSTRAINT synthetic_customer_wallet_bindings_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_customer_wallet_versions
    ADD CONSTRAINT synthetic_customer_wallet_ver_provider_wallet_ref_person_i_fkey FOREIGN KEY (provider, wallet_ref, person_id) REFERENCES finance.synthetic_customer_wallet_bindings(provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_customer_wallet_versions
    ADD CONSTRAINT synthetic_customer_wallet_versions_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_wallet_change_decisions(request_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_bindings
    ADD CONSTRAINT synthetic_merchant_wallet_bin_provider_wallet_ref_person_i_fkey FOREIGN KEY (provider, wallet_ref, person_id) REFERENCES finance.synthetic_wallet_owners(provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_bindings
    ADD CONSTRAINT synthetic_merchant_wallet_bindings_merchant_id_person_id_fkey FOREIGN KEY (merchant_id, person_id) REFERENCES merchants.merchants(id, person_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_change_decisions
    ADD CONSTRAINT synthetic_merchant_wallet_change_decisi_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_change_decisions
    ADD CONSTRAINT synthetic_merchant_wallet_change_decisions_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_merchant_wallet_change_requests(request_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_change_requests
    ADD CONSTRAINT synthetic_merchant_wallet_change_req_merchant_id_person_id_fkey FOREIGN KEY (merchant_id, person_id) REFERENCES merchants.merchants(id, person_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_change_requests
    ADD CONSTRAINT synthetic_merchant_wallet_change_requests_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_versions
    ADD CONSTRAINT synthetic_merchant_wallet_ver_provider_wallet_ref_person_i_fkey FOREIGN KEY (provider, wallet_ref, person_id, merchant_id) REFERENCES finance.synthetic_merchant_wallet_bindings(provider, wallet_ref, person_id, merchant_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_versions
    ADD CONSTRAINT synthetic_merchant_wallet_versions_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_merchant_wallet_change_decisions(request_id);

ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_provider_wallet_ref_fkey FOREIGN KEY (provider, wallet_ref) REFERENCES finance.synthetic_customer_wallet_bindings(provider, wallet_ref);

ALTER TABLE ONLY finance.synthetic_wallet_change_decisions
    ADD CONSTRAINT synthetic_wallet_change_decisions_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_wallet_change_requests(request_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_decisions
    ADD CONSTRAINT synthetic_wallet_change_decisions_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_wallet_change_requests
    ADD CONSTRAINT synthetic_wallet_change_requests_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_wallet_owners
    ADD CONSTRAINT synthetic_wallet_owners_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_wallet_proof_ids
    ADD CONSTRAINT synthetic_wallet_proof_ids_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_wallet_request_ids(request_id);

ALTER TABLE ONLY finance.synthetic_wallet_request_ids
    ADD CONSTRAINT synthetic_wallet_request_ids_merchant_id_fkey FOREIGN KEY (merchant_id) REFERENCES merchants.merchants(id);

ALTER TABLE ONLY finance.synthetic_wallet_request_ids
    ADD CONSTRAINT synthetic_wallet_request_ids_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_wallet_reviewers
    ADD CONSTRAINT synthetic_wallet_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);
