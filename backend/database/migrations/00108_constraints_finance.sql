-- +goose Up
ALTER TABLE ONLY finance.accounts
    ADD CONSTRAINT accounts_owner_type_owner_id_account_kind_currency_key UNIQUE (owner_type, owner_id, account_kind, currency);

ALTER TABLE ONLY finance.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY finance.agreement_activations
    ADD CONSTRAINT agreement_activations_evidence_ref_key UNIQUE (evidence_ref);

ALTER TABLE ONLY finance.agreement_activations
    ADD CONSTRAINT agreement_activations_pkey PRIMARY KEY (version_id);

ALTER TABLE ONLY finance.agreement_activations
    ADD CONSTRAINT agreement_activations_store_id_currency_effective_excl EXCLUDE USING gist (store_id WITH =, currency WITH =, effective WITH &&);

ALTER TABLE ONLY finance.agreement_consents
    ADD CONSTRAINT agreement_consents_evidence_ref_key UNIQUE (evidence_ref);

ALTER TABLE ONLY finance.agreement_consents
    ADD CONSTRAINT agreement_consents_pkey PRIMARY KEY (version_id);

ALTER TABLE ONLY finance.agreement_consents
    ADD CONSTRAINT agreement_consents_version_id_person_id_key UNIQUE (version_id, person_id);

ALTER TABLE ONLY finance.agreement_reviews
    ADD CONSTRAINT agreement_reviews_evidence_ref_key UNIQUE (evidence_ref);

ALTER TABLE ONLY finance.agreement_reviews
    ADD CONSTRAINT agreement_reviews_pkey PRIMARY KEY (version_id);

ALTER TABLE ONLY finance.captain_coverage_totals
    ADD CONSTRAINT captain_coverage_totals_pkey PRIMARY KEY (captain_id, currency);

ALTER TABLE ONLY finance.captain_pay_cutover
    ADD CONSTRAINT captain_pay_cutover_pkey PRIMARY KEY (singleton);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_collect_request_id_key UNIQUE (collect_request_id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_handover_request_id_key UNIQUE (handover_request_id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.cod_reservations
    ADD CONSTRAINT cod_reservations_pkey PRIMARY KEY (order_id, assignment_revision);

ALTER TABLE ONLY finance.cod_source_allocations
    ADD CONSTRAINT cod_source_allocations_pkey PRIMARY KEY (order_id, assignment_revision);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_refund_entry_id_key UNIQUE (refund_entry_id);

ALTER TABLE ONLY finance.inspected_wallet_refunds
    ADD CONSTRAINT inspected_wallet_refunds_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.journal_entries
    ADD CONSTRAINT journal_entries_idempotency_key_key UNIQUE (idempotency_key);

ALTER TABLE ONLY finance.journal_entries
    ADD CONSTRAINT journal_entries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolutions_order_id_assignment_revision_key UNIQUE (order_id, assignment_revision);

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolutions_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.order_commission_terms
    ADD CONSTRAINT order_commission_terms_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_hold_entry_id_key UNIQUE (hold_entry_id);

ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY finance.order_payment_attempts
    ADD CONSTRAINT order_payment_attempts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.order_tender_splits
    ADD CONSTRAINT order_tender_splits_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.order_tenders
    ADD CONSTRAINT order_tenders_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_refund_entry_id_key UNIQUE (refund_entry_id);

ALTER TABLE ONLY finance.partial_inspected_wallet_refunds
    ADD CONSTRAINT partial_inspected_wallet_refunds_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.postings
    ADD CONSTRAINT postings_pkey PRIMARY KEY (id);

ALTER TABLE ONLY finance.return_evidence_attestations
    ADD CONSTRAINT return_evidence_attestations_pkey PRIMARY KEY (order_id, item_id, evidence_version);

ALTER TABLE ONLY finance.store_agreement_versions
    ADD CONSTRAINT store_agreement_versions_id_commission_bps_key UNIQUE (id, commission_bps);

ALTER TABLE ONLY finance.store_agreement_versions
    ADD CONSTRAINT store_agreement_versions_id_store_id_currency_effective_key UNIQUE (id, store_id, currency, effective);

ALTER TABLE ONLY finance.store_agreement_versions
    ADD CONSTRAINT store_agreement_versions_pkey PRIMARY KEY (id);

ALTER TABLE ONLY finance.store_commission_policy_receipts
    ADD CONSTRAINT store_commission_policy_receipts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.store_commission_publishers
    ADD CONSTRAINT store_commission_publishers_pkey PRIMARY KEY (person_id, store_id);

ALTER TABLE ONLY finance.store_commissions
    ADD CONSTRAINT store_commissions_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY finance.synthetic_captain_earnings
    ADD CONSTRAINT synthetic_captain_earnings_entry_id_key UNIQUE (entry_id);

ALTER TABLE ONLY finance.synthetic_captain_earnings
    ADD CONSTRAINT synthetic_captain_earnings_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_approvers
    ADD CONSTRAINT synthetic_captain_pay_approvers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignm_order_id_assignment_revision__key UNIQUE (order_id, assignment_revision, captain_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignments_pkey PRIMARY KEY (order_id, assignment_revision);

ALTER TABLE ONLY finance.synthetic_captain_pay_policies
    ADD CONSTRAINT synthetic_captain_pay_policies_pkey PRIMARY KEY (version);

ALTER TABLE ONLY finance.synthetic_captain_pay_policies
    ADD CONSTRAINT synthetic_captain_pay_policies_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.synthetic_captain_payout_cancellations
    ADD CONSTRAINT synthetic_captain_payout_cancellations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_hold_entry_id_key UNIQUE (hold_entry_id);

ALTER TABLE ONLY finance.synthetic_captain_payouts
    ADD CONSTRAINT synthetic_captain_payouts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_bindings
    ADD CONSTRAINT synthetic_captain_wallet_bind_provider_wallet_ref_person_id_key UNIQUE (provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_bindings
    ADD CONSTRAINT synthetic_captain_wallet_bindings_pkey PRIMARY KEY (provider, wallet_ref);

ALTER TABLE ONLY finance.synthetic_captain_wallet_change_decisions
    ADD CONSTRAINT synthetic_captain_wallet_change_decisions_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_change_requests
    ADD CONSTRAINT synthetic_captain_wallet_change_requests_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_captain_wallet_versions
    ADD CONSTRAINT synthetic_captain_wallet_versions_pkey PRIMARY KEY (person_id, provider, version);

ALTER TABLE ONLY finance.synthetic_captain_wallet_versions
    ADD CONSTRAINT synthetic_captain_wallet_versions_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.synthetic_customer_wallet_bindings
    ADD CONSTRAINT synthetic_customer_wallet_bindings_pkey PRIMARY KEY (provider, wallet_ref);

ALTER TABLE ONLY finance.synthetic_customer_wallet_versions
    ADD CONSTRAINT synthetic_customer_wallet_versions_pkey PRIMARY KEY (person_id, provider, version);

ALTER TABLE ONLY finance.synthetic_customer_wallet_versions
    ADD CONSTRAINT synthetic_customer_wallet_versions_request_id_key UNIQUE (request_id);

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

ALTER TABLE ONLY finance.synthetic_merchant_wallet_bindings
    ADD CONSTRAINT synthetic_merchant_wallet_bin_provider_wallet_ref_person_id_key UNIQUE (provider, wallet_ref, person_id, merchant_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_bindings
    ADD CONSTRAINT synthetic_merchant_wallet_bindings_pkey PRIMARY KEY (provider, wallet_ref);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_change_decisions
    ADD CONSTRAINT synthetic_merchant_wallet_change_decisions_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_change_requests
    ADD CONSTRAINT synthetic_merchant_wallet_change_requests_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_versions
    ADD CONSTRAINT synthetic_merchant_wallet_versions_pkey PRIMARY KEY (merchant_id, provider, version);

ALTER TABLE ONLY finance.synthetic_merchant_wallet_versions
    ADD CONSTRAINT synthetic_merchant_wallet_versions_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.synthetic_payout_identities
    ADD CONSTRAINT synthetic_payout_identities_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_payout_reviewers
    ADD CONSTRAINT synthetic_payout_reviewers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY finance.synthetic_refund_approvers
    ADD CONSTRAINT synthetic_refund_approvers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_entry_id_key UNIQUE (entry_id);

ALTER TABLE ONLY finance.synthetic_topups
    ADD CONSTRAINT synthetic_topups_pkey PRIMARY KEY (provider, transfer_ref);

ALTER TABLE ONLY finance.synthetic_customer_wallet_bindings
    ADD CONSTRAINT synthetic_wallet_binding_owner UNIQUE (provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_decisions
    ADD CONSTRAINT synthetic_wallet_change_decisions_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_decisions
    ADD CONSTRAINT synthetic_wallet_change_decisions_proof_id_key UNIQUE (proof_id);

ALTER TABLE ONLY finance.synthetic_wallet_change_requests
    ADD CONSTRAINT synthetic_wallet_change_requests_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_wallet_owners
    ADD CONSTRAINT synthetic_wallet_owners_pkey PRIMARY KEY (provider, wallet_ref);

ALTER TABLE ONLY finance.synthetic_wallet_owners
    ADD CONSTRAINT synthetic_wallet_owners_provider_wallet_ref_person_id_key UNIQUE (provider, wallet_ref, person_id);

ALTER TABLE ONLY finance.synthetic_wallet_proof_ids
    ADD CONSTRAINT synthetic_wallet_proof_ids_pkey PRIMARY KEY (proof_id);

ALTER TABLE ONLY finance.synthetic_wallet_proof_ids
    ADD CONSTRAINT synthetic_wallet_proof_ids_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY finance.synthetic_wallet_request_ids
    ADD CONSTRAINT synthetic_wallet_request_ids_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_wallet_reviewers
    ADD CONSTRAINT synthetic_wallet_reviewers_pkey PRIMARY KEY (person_id);

CREATE INDEX cod_custody_captain_idx ON finance.cod_custody USING btree (captain_person_id, collected_at DESC);

CREATE INDEX cod_custody_status_idx ON finance.cod_custody USING btree (status, collected_at DESC);

CREATE UNIQUE INDEX cod_one_active_reservation ON finance.cod_reservations USING btree (order_id) WHERE (state = 'reserved'::text);

CREATE INDEX cod_reserved_account ON finance.cod_reservations USING btree (account_id) WHERE (state = 'reserved'::text);

CREATE INDEX order_refund_reference_idx ON finance.journal_entries USING btree (reference_id) WHERE (reference_type = 'order_refund'::text);

CREATE INDEX postings_account_idx ON finance.postings USING btree (account_id, id);

CREATE INDEX postings_entry_idx ON finance.postings USING btree (entry_id);

CREATE INDEX store_commission_policy_receipts_store_id_result_revision_idx ON finance.store_commission_policy_receipts USING btree (store_id, result_revision);

CREATE INDEX synthetic_captain_pay_policies_currency_version_idx ON finance.synthetic_captain_pay_policies USING btree (currency, version DESC);

CREATE UNIQUE INDEX synthetic_merchant_payout_one_terminal ON finance.synthetic_payout_results USING btree (request_id) WHERE (status = ANY (ARRAY['confirmed'::text, 'failed'::text]));
