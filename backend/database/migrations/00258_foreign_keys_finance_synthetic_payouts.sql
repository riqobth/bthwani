-- +goose Up
ALTER TABLE ONLY finance.synthetic_captain_payout_cancellations
    ADD CONSTRAINT synthetic_captain_payout_cancellations_person_id_fkey FOREIGN KEY (person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.synthetic_captain_payout_cancellations
    ADD CONSTRAINT synthetic_captain_payout_cancellations_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_payout_identities(request_id);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_hold_entry_id_fkey FOREIGN KEY (hold_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_person_id_fkey FOREIGN KEY (person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_person_id_provider_binding_versi_fkey FOREIGN KEY (person_id, provider, binding_version) REFERENCES finance.synthetic_captain_wallet_versions(person_id, provider, version);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_provider_wallet_ref_person_id_fkey FOREIGN KEY (provider, wallet_ref, person_id) REFERENCES finance.synthetic_captain_wallet_bindings(provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_payout_identities(request_id);

ALTER TABLE ONLY finance.synthetic_merchant_payout_cancellations
    ADD CONSTRAINT synthetic_merchant_payout_cancellati_merchant_id_person_id_fkey FOREIGN KEY (merchant_id, person_id) REFERENCES merchants.merchants(id, person_id);

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_merchant_payout_results_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_merchant_payout_results_settlement_entry_id_fkey FOREIGN KEY (settlement_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_merchant_payout_reviews_release_entry_id_fkey FOREIGN KEY (release_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_merchant_payout_reviews_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_merchant_payouts
    ADD CONSTRAINT synthetic_merchant_payouts_hold_entry_id_fkey FOREIGN KEY (hold_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_merchant_payouts
    ADD CONSTRAINT synthetic_merchant_payouts_merchant_id_person_id_fkey FOREIGN KEY (merchant_id, person_id) REFERENCES merchants.merchants(id, person_id);

ALTER TABLE ONLY finance.synthetic_merchant_payouts
    ADD CONSTRAINT synthetic_merchant_payouts_merchant_id_provider_binding_ve_fkey FOREIGN KEY (merchant_id, provider, binding_version) REFERENCES finance.synthetic_merchant_wallet_versions(merchant_id, provider, version);

ALTER TABLE ONLY finance.synthetic_merchant_payouts
    ADD CONSTRAINT synthetic_merchant_payouts_provider_wallet_ref_person_id_m_fkey FOREIGN KEY (provider, wallet_ref, person_id, merchant_id) REFERENCES finance.synthetic_merchant_wallet_bindings(provider, wallet_ref, person_id, merchant_id);

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_payout_results_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_payout_identities(request_id);

ALTER TABLE ONLY finance.synthetic_payout_reviewers
    ADD CONSTRAINT synthetic_payout_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_payout_reviews_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_payout_identities(request_id);
