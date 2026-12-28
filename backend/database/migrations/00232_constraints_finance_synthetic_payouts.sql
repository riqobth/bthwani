-- +goose Up
ALTER TABLE ONLY finance.synthetic_captain_payout_cancellations
    ADD CONSTRAINT synthetic_captain_payout_cancellations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_hold_entry_id_key UNIQUE (hold_entry_id);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_merchant_payout_cancellations
    ADD CONSTRAINT synthetic_merchant_payout_cancellations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_merchant_payout_results_pkey PRIMARY KEY (request_id, status);

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_merchant_payout_results_settlement_entry_id_key UNIQUE (settlement_entry_id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_merchant_payout_reviews_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_merchant_payout_reviews_release_entry_id_key UNIQUE (release_entry_id);

ALTER TABLE ONLY finance.synthetic_merchant_payouts
    ADD CONSTRAINT synthetic_merchant_payouts_hold_entry_id_key UNIQUE (hold_entry_id);

ALTER TABLE ONLY finance.synthetic_merchant_payouts
    ADD CONSTRAINT synthetic_merchant_payouts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_payout_identities
    ADD CONSTRAINT synthetic_payout_identities_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_payout_reviewers
    ADD CONSTRAINT synthetic_payout_reviewers_pkey PRIMARY KEY (person_id);

CREATE UNIQUE INDEX synthetic_merchant_payout_one_terminal ON finance.synthetic_payout_results USING btree (request_id) WHERE (status = ANY (ARRAY['confirmed'::text, 'failed'::text]));
