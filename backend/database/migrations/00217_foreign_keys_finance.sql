-- +goose Up
ALTER TABLE ONLY finance.agreement_activations
    ADD CONSTRAINT agreement_activations_activated_by_fkey FOREIGN KEY (activated_by) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.agreement_activations
    ADD CONSTRAINT agreement_activations_version_id_fkey FOREIGN KEY (version_id) REFERENCES finance.agreement_reviews(version_id);

ALTER TABLE ONLY finance.agreement_activations
    ADD CONSTRAINT agreement_activations_version_id_store_id_currency_effecti_fkey FOREIGN KEY (version_id, store_id, currency, effective) REFERENCES finance.store_agreement_versions(id, store_id, currency, effective);

ALTER TABLE ONLY finance.agreement_consents
    ADD CONSTRAINT agreement_consents_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.agreement_consents
    ADD CONSTRAINT agreement_consents_version_id_fkey FOREIGN KEY (version_id) REFERENCES finance.store_agreement_versions(id);

ALTER TABLE ONLY finance.agreement_reviews
    ADD CONSTRAINT agreement_reviews_reviewer_person_id_fkey FOREIGN KEY (reviewer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.agreement_reviews
    ADD CONSTRAINT agreement_reviews_version_id_consenting_person_id_fkey FOREIGN KEY (version_id, consenting_person_id) REFERENCES finance.agreement_consents(version_id, person_id);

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

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolution_order_id_assignment_revision_fkey FOREIGN KEY (order_id, assignment_revision, captain_id) REFERENCES finance.synthetic_captain_pay_assignments(order_id, assignment_revision, captain_id);

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolutions_policy_version_fkey FOREIGN KEY (policy_version) REFERENCES finance.synthetic_captain_pay_policies(version);

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolutions_reviewer_id_fkey FOREIGN KEY (reviewer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.order_commission_terms
    ADD CONSTRAINT order_commission_terms_agreement_version_id_commission_bps_fkey FOREIGN KEY (agreement_version_id, commission_bps) REFERENCES finance.store_agreement_versions(id, commission_bps);

ALTER TABLE ONLY finance.order_commission_terms
    ADD CONSTRAINT order_commission_terms_agreement_version_id_fkey FOREIGN KEY (agreement_version_id) REFERENCES finance.agreement_activations(version_id);

ALTER TABLE ONLY finance.order_commission_terms
    ADD CONSTRAINT order_commission_terms_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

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

ALTER TABLE ONLY finance.postings
    ADD CONSTRAINT postings_account_id_fkey FOREIGN KEY (account_id) REFERENCES finance.accounts(id);

ALTER TABLE ONLY finance.postings
    ADD CONSTRAINT postings_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.return_evidence_attestations
    ADD CONSTRAINT return_evidence_attestations_attested_by_fkey FOREIGN KEY (attested_by) REFERENCES operators.operators(id);

ALTER TABLE ONLY finance.return_evidence_attestations
    ADD CONSTRAINT return_evidence_attestations_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.return_inspections(order_id, item_id);

ALTER TABLE ONLY finance.store_agreement_versions
    ADD CONSTRAINT store_agreement_versions_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY finance.store_commission_policy_receipts
    ADD CONSTRAINT store_commission_policy_receipts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.store_commission_policy_receipts
    ADD CONSTRAINT store_commission_policy_receipts_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY finance.store_commission_publishers
    ADD CONSTRAINT store_commission_publishers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.store_commission_publishers
    ADD CONSTRAINT store_commission_publishers_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY finance.store_commissions
    ADD CONSTRAINT store_commissions_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY finance.synthetic_captain_earnings
    ADD CONSTRAINT synthetic_captain_earnings_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_captain_earnings
    ADD CONSTRAINT synthetic_captain_earnings_order_id_assignment_revision_ca_fkey FOREIGN KEY (order_id, assignment_revision, captain_id) REFERENCES finance.synthetic_captain_pay_assignments(order_id, assignment_revision, captain_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_approvers
    ADD CONSTRAINT synthetic_captain_pay_approvers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignm_order_id_assignment_revision_fkey FOREIGN KEY (order_id, assignment_revision) REFERENCES fulfillment.events(order_id, revision);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignments_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignments_policy_version_fkey FOREIGN KEY (policy_version) REFERENCES finance.synthetic_captain_pay_policies(version);

ALTER TABLE ONLY finance.synthetic_captain_pay_policies
    ADD CONSTRAINT synthetic_captain_pay_policies_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES identity.people(id);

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

ALTER TABLE ONLY finance.synthetic_payout_results
    ADD CONSTRAINT synthetic_payout_results_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_payout_identities(request_id);

ALTER TABLE ONLY finance.synthetic_payout_reviewers
    ADD CONSTRAINT synthetic_payout_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_payout_reviews
    ADD CONSTRAINT synthetic_payout_reviews_request_id_fkey FOREIGN KEY (request_id) REFERENCES finance.synthetic_payout_identities(request_id);

ALTER TABLE ONLY finance.synthetic_refund_approvers
    ADD CONSTRAINT synthetic_refund_approvers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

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
