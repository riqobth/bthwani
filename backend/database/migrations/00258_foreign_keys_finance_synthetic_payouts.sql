-- +goose Up
ALTER TABLE ONLY finance.synthetic_payout_cancellations
    ADD CONSTRAINT synthetic_payout_cancellations_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_payout_cancellations
    ADD CONSTRAINT synthetic_payout_cancellations_merchant_id_person_id_fkey FOREIGN KEY (merchant_id, person_id) REFERENCES merchants.merchants(id, person_id);

ALTER TABLE ONLY finance.synthetic_payouts
    ADD CONSTRAINT synthetic_payouts_hold_entry_id_fkey FOREIGN KEY (hold_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_payouts
    ADD CONSTRAINT synthetic_payouts_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_payouts
    ADD CONSTRAINT synthetic_payouts_merchant_id_person_id_fkey FOREIGN KEY (merchant_id, person_id) REFERENCES merchants.merchants(id, person_id);

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_payout_results_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_payouts(request_id);

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_payout_results_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_payout_results_settlement_entry_id_fkey FOREIGN KEY (settlement_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_payout_reviews_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_payouts(request_id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_payout_reviews_release_entry_id_fkey FOREIGN KEY (release_entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_payout_reviews_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_payout_reviewers
    ADD CONSTRAINT synthetic_payout_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);
