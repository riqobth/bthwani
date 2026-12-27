-- +goose Up
ALTER TABLE ONLY appearance.applications
    ADD CONSTRAINT applications_pkey PRIMARY KEY (app);

ALTER TABLE ONLY appearance.personal
    ADD CONSTRAINT personal_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_pkey PRIMARY KEY (app, revision);

ALTER TABLE ONLY catalog.bundle_publication_commands
    ADD CONSTRAINT bundle_publication_commands_pkey PRIMARY KEY (store_id, request_id);

ALTER TABLE ONLY catalog.bundle_publications
    ADD CONSTRAINT bundle_publications_pkey PRIMARY KEY (recipe_id);

ALTER TABLE ONLY catalog.bundle_recipe_components
    ADD CONSTRAINT bundle_recipe_components_pkey PRIMARY KEY (recipe_id, item_id);

ALTER TABLE ONLY catalog.bundle_recipes
    ADD CONSTRAINT bundle_recipes_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.bundle_recipes
    ADD CONSTRAINT bundle_recipes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.bundle_recipes
    ADD CONSTRAINT bundle_recipes_store_id_request_id_key UNIQUE (store_id, request_id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_store_id_request_id_key UNIQUE (store_id, request_id);

ALTER TABLE ONLY catalog.offer_import_jobs
    ADD CONSTRAINT offer_import_jobs_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.private_offer_intents
    ADD CONSTRAINT private_offer_intents_pkey PRIMARY KEY (offer_id);

ALTER TABLE ONLY catalog.private_sku_image_events
    ADD CONSTRAINT private_sku_image_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.product_categories
    ADD CONSTRAINT product_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.product_category_creations
    ADD CONSTRAINT product_category_creations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY catalog.product_category_events
    ADD CONSTRAINT product_category_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_store_id_request_id_key UNIQUE (store_id, request_id);

ALTER TABLE ONLY catalog.product_category_terms
    ADD CONSTRAINT product_category_terms_pkey PRIMARY KEY (term);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.shared_catalogue_events
    ADD CONSTRAINT shared_catalogue_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.shared_catalogue_offer_intents
    ADD CONSTRAINT shared_catalogue_offer_intents_pkey PRIMARY KEY (offer_id);

ALTER TABLE ONLY catalog.shared_offer_intents
    ADD CONSTRAINT shared_offer_intents_pkey PRIMARY KEY (offer_id);

ALTER TABLE ONLY catalog.shared_product_creations
    ADD CONSTRAINT shared_product_creations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY catalog.shared_products
    ADD CONSTRAINT shared_products_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.shared_variant_images
    ADD CONSTRAINT shared_variant_images_pkey PRIMARY KEY (variant_id);

ALTER TABLE ONLY catalog.shared_variants
    ADD CONSTRAINT shared_variants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.shared_variants
    ADD CONSTRAINT shared_variants_product_id_label_key UNIQUE (product_id, label);

ALTER TABLE ONLY catalog.sku_gtins
    ADD CONSTRAINT sku_gtins_pkey PRIMARY KEY (sku_id);

ALTER TABLE ONLY catalog.sku_gtins
    ADD CONSTRAINT sku_gtins_store_id_gtin_key UNIQUE (store_id, gtin);

ALTER TABLE ONLY catalog.sku_images
    ADD CONSTRAINT sku_images_pkey PRIMARY KEY (sku_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_recipe_scope UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_stock_snapshot UNIQUE (id, stock_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_items_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_items_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT store_shared_variant UNIQUE (store_id, shared_variant_id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_variant_id_key UNIQUE (variant_id);

ALTER TABLE ONLY catalog.variable_offer_terms
    ADD CONSTRAINT variable_offer_terms_pkey PRIMARY KEY (item_id);

ALTER TABLE ONLY catalog.variable_offer_update_receipts
    ADD CONSTRAINT variable_offer_update_receipts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_id_store_id_key UNIQUE (id, store_id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_product_id_key UNIQUE (product_id);

ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.cash_order_confirmations
    ADD CONSTRAINT cash_order_confirmations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_id_customer_person_id_key UNIQUE (id, customer_person_id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.measured_return_receipts
    ADD CONSTRAINT measured_return_receipts_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_measured_quantities
    ADD CONSTRAINT order_measured_quantities_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_message_audio
    ADD CONSTRAINT order_message_audio_pkey PRIMARY KEY (message_id);

ALTER TABLE ONLY commerce.order_message_documents
    ADD CONSTRAINT order_message_documents_pkey PRIMARY KEY (message_id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_pkey PRIMARY KEY (order_id, reader_id, reader_role);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_order_id_sender_id_sender_role_request_id_key UNIQUE (order_id, sender_id, sender_role, request_id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.order_pack_measurements
    ADD CONSTRAINT order_pack_measurements_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY commerce.order_pickup_locations
    ADD CONSTRAINT order_pickup_locations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.order_saved_addresses
    ADD CONSTRAINT order_saved_addresses_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_pkey PRIMARY KEY (order_id, item_id);

ALTER TABLE ONLY content.banner_image_history
    ADD CONSTRAINT banner_image_history_pkey PRIMARY KEY (banner_id, banner_revision);

ALTER TABLE ONLY content.banners
    ADD CONSTRAINT banners_pkey PRIMARY KEY (id);

ALTER TABLE ONLY content.category_icons
    ADD CONSTRAINT category_icons_pkey PRIMARY KEY (digest);

ALTER TABLE ONLY developer.api_credentials
    ADD CONSTRAINT api_credentials_key_prefix_key UNIQUE (key_prefix);

ALTER TABLE ONLY developer.api_credentials
    ADD CONSTRAINT api_credentials_pkey PRIMARY KEY (id);

ALTER TABLE ONLY developer.grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, capability);

ALTER TABLE ONLY developer.scope_grants
    ADD CONSTRAINT scope_grants_pkey PRIMARY KEY (person_id, capability, owner_scope);

ALTER TABLE ONLY developer.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_endpoint_id_event_id_attempt_key UNIQUE (endpoint_id, event_id, attempt);

ALTER TABLE ONLY developer.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY developer.webhook_endpoints
    ADD CONSTRAINT webhook_endpoints_pkey PRIMARY KEY (id);

ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_pkey PRIMARY KEY (customer_id, item_id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_pkey PRIMARY KEY (customer_id, store_id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_pkey PRIMARY KEY (id);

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

ALTER TABLE ONLY fulfillment.arrival_challenges
    ADD CONSTRAINT arrival_challenges_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.assignment_documents
    ADD CONSTRAINT assignment_documents_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.captain_maintenance_reminders
    ADD CONSTRAINT captain_maintenance_reminders_pkey PRIMARY KEY (captain_person_id);

ALTER TABLE ONLY fulfillment.captain_vehicle_documents
    ADD CONSTRAINT captain_vehicle_documents_pkey PRIMARY KEY (captain_person_id, doc_type);

ALTER TABLE ONLY fulfillment.captain_vehicles
    ADD CONSTRAINT captain_vehicles_pkey PRIMARY KEY (captain_person_id);

ALTER TABLE ONLY fulfillment.captains
    ADD CONSTRAINT captains_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.events
    ADD CONSTRAINT events_pkey PRIMARY KEY (order_id, revision);

ALTER TABLE ONLY fulfillment.legacy_active_task_inventory
    ADD CONSTRAINT legacy_active_task_inventory_pkey PRIMARY KEY (kind, task_id);

ALTER TABLE ONLY fulfillment.legacy_vehicle_hold_bindings
    ADD CONSTRAINT legacy_vehicle_hold_bindings_pkey PRIMARY KEY (legacy_hold_id);

ALTER TABLE ONLY fulfillment.live_locations
    ADD CONSTRAINT live_locations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.location_session_revocations
    ADD CONSTRAINT location_session_revocations_pkey PRIMARY KEY (order_id, captain_id, session_id);

ALTER TABLE ONLY fulfillment.location_sessions
    ADD CONSTRAINT location_sessions_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.memberships
    ADD CONSTRAINT memberships_pkey PRIMARY KEY (person_id, store_id);

ALTER TABLE ONLY fulfillment.pickup_locations
    ADD CONSTRAINT pickup_locations_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY fulfillment.registered_vehicle_holds
    ADD CONSTRAINT registered_vehicle_holds_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_legacy_captain_id_key UNIQUE (legacy_captain_id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.shopping_group_commands
    ADD CONSTRAINT shopping_group_commands_pkey PRIMARY KEY (actor_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_group_events
    ADD CONSTRAINT shopping_group_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.shopping_group_items
    ADD CONSTRAINT shopping_group_items_pkey PRIMARY KEY (group_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_group_proof_commands
    ADD CONSTRAINT shopping_group_proof_commands_pkey PRIMARY KEY (actor_id, command_id);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_code_digest_key UNIQUE (code_digest);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_code_key UNIQUE (code);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_pkey PRIMARY KEY (group_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_reservation_id_key UNIQUE (reservation_id);

ALTER TABLE ONLY fulfillment.shopping_legacy_custody
    ADD CONSTRAINT shopping_legacy_custody_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_activation
    ADD CONSTRAINT vehicle_assignment_activation_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_commands
    ADD CONSTRAINT vehicle_assignment_commands_pkey PRIMARY KEY (actor_id, request_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_document_reviewers
    ADD CONSTRAINT vehicle_assignment_document_reviewers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_operators
    ADD CONSTRAINT vehicle_assignment_operators_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_kind_task_id_claim_revision_key UNIQUE (kind, task_id, claim_revision);

ALTER TABLE ONLY fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_document_review_history
    ADD CONSTRAINT vehicle_document_review_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_fuel_reports
    ADD CONSTRAINT vehicle_fuel_reports_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_fuel_reports
    ADD CONSTRAINT vehicle_fuel_reports_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY fulfillment.vehicle_identity_authorities
    ADD CONSTRAINT vehicle_identity_authorities_pkey PRIMARY KEY (namespace);

ALTER TABLE ONLY fulfillment.vehicle_inspection_reports
    ADD CONSTRAINT vehicle_inspection_reports_captain_person_id_request_id_key UNIQUE (captain_person_id, request_id);

ALTER TABLE ONLY fulfillment.vehicle_inspection_reports
    ADD CONSTRAINT vehicle_inspection_reports_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_policy_publishers
    ADD CONSTRAINT vehicle_policy_publishers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_registry_commands
    ADD CONSTRAINT vehicle_registry_commands_pkey PRIMARY KEY (actor_id, request_id);

ALTER TABLE ONLY fulfillment.vehicle_registry_history
    ADD CONSTRAINT vehicle_registry_history_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_registry_history
    ADD CONSTRAINT vehicle_registry_history_vehicle_id_revision_key UNIQUE (vehicle_id, revision);

ALTER TABLE ONLY fulfillment.vehicle_registry_reviewers
    ADD CONSTRAINT vehicle_registry_reviewers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_registry_selections
    ADD CONSTRAINT vehicle_registry_selections_pkey PRIMARY KEY (captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_pkey PRIMARY KEY (id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_place_request_id_key UNIQUE (place_request_id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_release_request_id_key UNIQUE (release_request_id);

ALTER TABLE ONLY fulfillment.vehicle_safety_officers
    ADD CONSTRAINT vehicle_safety_officers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY fulfillment.vehicle_service_policies
    ADD CONSTRAINT vehicle_service_policies_pkey PRIMARY KEY (service, version);

ALTER TABLE ONLY fulfillment.vehicle_service_policy_heads
    ADD CONSTRAINT vehicle_service_policy_heads_pkey PRIMARY KEY (service);

ALTER TABLE ONLY geography.cities
    ADD CONSTRAINT cities_pkey PRIMARY KEY (id);

ALTER TABLE ONLY geography.city_operating_hours
    ADD CONSTRAINT city_operating_hours_pkey PRIMARY KEY (city_id);

ALTER TABLE ONLY geography.customer_addresses
    ADD CONSTRAINT customer_addresses_pkey PRIMARY KEY (id);

ALTER TABLE ONLY geography.service_areas
    ADD CONSTRAINT service_areas_pkey PRIMARY KEY (id);

ALTER TABLE ONLY identity.store_access_grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, store_id);

ALTER TABLE ONLY identity.identity_links
    ADD CONSTRAINT identity_links_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY identity.identity_links
    ADD CONSTRAINT identity_links_pkey PRIMARY KEY (provider_subject);

ALTER TABLE ONLY identity.people
    ADD CONSTRAINT people_pkey PRIMARY KEY (id);

ALTER TABLE ONLY identity.retired_subjects
    ADD CONSTRAINT retired_subjects_pkey PRIMARY KEY (provider_subject);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_pkey PRIMARY KEY (store_id, person_id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_sequence_id_key UNIQUE (sequence_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.count_approvals
    ADD CONSTRAINT count_approvals_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_pkey PRIMARY KEY (order_id, expected_revision);

ALTER TABLE ONLY inventory.fixed_sale_packs
    ADD CONSTRAINT fixed_sale_packs_pkey PRIMARY KEY (stock_id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_pkey PRIMARY KEY (batch_id, order_id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_order_id_reference_key UNIQUE (order_id, reference);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_order_id_key UNIQUE (order_id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_pkey PRIMARY KEY (receipt_id);

ALTER TABLE ONLY inventory.reservation_lot_allocations
    ADD CONSTRAINT reservation_lot_allocations_pkey PRIMARY KEY (order_id, stock_id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_pkey PRIMARY KEY (order_id, stock_id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_pkey PRIMARY KEY (shipment_id, lot_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_id_catalog_stock_id_key UNIQUE (id, catalog_stock_id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_id_key UNIQUE (id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_pkey PRIMARY KEY (stock_id, lot_id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_root_stock_id_code_unit_key UNIQUE (root_stock_id, code, unit);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_offer_basis UNIQUE (id, sku_id, unit);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_parent_stock_id_branch_id_key UNIQUE (parent_stock_id, branch_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_stock_id_reference_key UNIQUE (stock_id, reference);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_stock_id_reference_key UNIQUE (stock_id, reference);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY inventory.variable_sale_units
    ADD CONSTRAINT variable_sale_units_pkey PRIMARY KEY (stock_id);

ALTER TABLE ONLY logistics.parcel_policy_head
    ADD CONSTRAINT parcel_policy_head_pkey PRIMARY KEY (singleton);

ALTER TABLE ONLY logistics.parcel_policy_versions
    ADD CONSTRAINT parcel_policy_versions_pkey PRIMARY KEY (version);

ALTER TABLE ONLY logistics.parcel_policy_versions
    ADD CONSTRAINT parcel_policy_versions_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_customer_person_id_request_id_key UNIQUE (customer_person_id, request_id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.discovery_categories
    ADD CONSTRAINT discovery_categories_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.discovery_category_creations
    ADD CONSTRAINT discovery_category_creations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY merchants.discovery_category_events
    ADD CONSTRAINT discovery_category_events_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchant_person_identity UNIQUE (id, person_id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchants_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchants_pkey PRIMARY KEY (id);

ALTER TABLE ONLY merchants.store_appearance
    ADD CONSTRAINT store_appearance_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_appearance_publications
    ADD CONSTRAINT store_appearance_publications_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_availability
    ADD CONSTRAINT store_availability_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_branches
    ADD CONSTRAINT store_branches_pkey PRIMARY KEY (store_id, id);

ALTER TABLE ONLY merchants.store_discovery_locations
    ADD CONSTRAINT store_discovery_locations_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY merchants.store_media_assets
    ADD CONSTRAINT store_media_assets_pkey PRIMARY KEY (store_id, kind, digest);

ALTER TABLE ONLY merchants.store_media_attestations
    ADD CONSTRAINT store_media_attestations_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_media
    ADD CONSTRAINT store_media_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_media_publications
    ADD CONSTRAINT store_media_publications_pkey PRIMARY KEY (store_id, revision);

ALTER TABLE ONLY merchants.store_owners
    ADD CONSTRAINT store_owners_pkey PRIMARY KEY (store_id);

ALTER TABLE ONLY merchants.store_schedule_closures
    ADD CONSTRAINT store_schedule_closures_pkey PRIMARY KEY (store_id, local_date);

ALTER TABLE ONLY merchants.store_service_areas
    ADD CONSTRAINT store_service_areas_pkey PRIMARY KEY (store_id, service_area_id);

ALTER TABLE ONLY merchants.stores
    ADD CONSTRAINT stores_pkey PRIMARY KEY (id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_customer_person_id_request_id_key UNIQUE (customer_person_id, request_id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_pkey PRIMARY KEY (id);

ALTER TABLE ONLY notifications.address_arrival_bells
    ADD CONSTRAINT address_arrival_bells_pkey PRIMARY KEY (address_id);

ALTER TABLE ONLY notifications.android_devices
    ADD CONSTRAINT android_devices_pkey PRIMARY KEY (installation_id);

ALTER TABLE ONLY notifications.android_devices
    ADD CONSTRAINT android_devices_token_key UNIQUE (token);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_installation_id_message_id_key UNIQUE (installation_id, message_id);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_installation_id_offer_order_id_offer_expir_key UNIQUE (installation_id, offer_order_id, offer_expires_at);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_pkey PRIMARY KEY (id);

ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_person_id_key UNIQUE (person_id);

ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_pkey PRIMARY KEY (id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_coupon_id_key UNIQUE (coupon_id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_pkey PRIMARY KEY (id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_pkey PRIMARY KEY (id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_store_id_code_key UNIQUE (store_id, code);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_pkey PRIMARY KEY (person_id, capability);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_request_id_key UNIQUE (request_id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_command_id_key UNIQUE (command_id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_pkey PRIMARY KEY (attempt_id, status);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_request_id_revision_key UNIQUE (request_id, revision);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_pkey PRIMARY KEY (id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT shopping_attempt_request_id UNIQUE (request_id, id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT shopping_request_creation_key UNIQUE (customer_person_id, creation_key);

ALTER TABLE ONLY shopping.site_publishers
    ADD CONSTRAINT site_publishers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_pkey PRIMARY KEY (site_id, revision);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_creation_key_key UNIQUE (creation_key);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_domain_key UNIQUE (domain);

ALTER TABLE ONLY shopping.sites
    ADD CONSTRAINT sites_pkey PRIMARY KEY (id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_customer_id_request_id_key UNIQUE (customer_id, request_id);

ALTER TABLE ONLY support.cases
    ADD CONSTRAINT cases_pkey PRIMARY KEY (id);

ALTER TABLE ONLY support.escalations
    ADD CONSTRAINT escalations_pkey PRIMARY KEY (case_id);

ALTER TABLE ONLY support.internal_notes
    ADD CONSTRAINT internal_notes_case_id_operator_id_request_id_key UNIQUE (case_id, operator_id, request_id);

ALTER TABLE ONLY support.internal_notes
    ADD CONSTRAINT internal_notes_pkey PRIMARY KEY (id);

ALTER TABLE ONLY support.messages
    ADD CONSTRAINT messages_case_id_actor_id_role_request_id_key UNIQUE (case_id, actor_id, role, request_id);

ALTER TABLE ONLY support.messages
    ADD CONSTRAINT messages_pkey PRIMARY KEY (id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_message_id_key UNIQUE (message_id);

ALTER TABLE ONLY support.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (id);

CREATE UNIQUE INDEX catalogue_gtin_scope ON catalog.shared_variants USING btree (COALESCE(scope_store_id, (0)::bigint), gtin) WHERE (gtin IS NOT NULL);

CREATE UNIQUE INDEX catalogue_pending_gtin ON catalog.catalogue_proposals USING btree (store_id, scope, gtin) WHERE ((state = 'pending'::text) AND (gtin <> ''::text));

CREATE UNIQUE INDEX catalogue_pending_name ON catalog.catalogue_proposals USING btree (store_id, scope, lower(title), lower(brand), lower(label)) WHERE (state = 'pending'::text);

CREATE UNIQUE INDEX catalogue_product_name_scope ON catalog.shared_products USING btree (COALESCE(scope_store_id, (0)::bigint), lower(title), lower(brand));

CREATE UNIQUE INDEX offer_import_one_open ON catalog.offer_import_jobs USING btree (store_id) WHERE (closed_at IS NULL);

CREATE UNIQUE INDEX pending_product_category_request ON catalog.product_category_requests USING btree (store_id, catalog.category_term(name_ar), COALESCE(parent_id, (0)::bigint)) WHERE (state = 'pending'::text);

CREATE INDEX product_categories_parent_order ON catalog.product_categories USING btree (parent_id, sort_order, id);

CREATE INDEX product_category_terms_category ON catalog.product_category_terms USING btree (category_id);

CREATE INDEX store_items_stock_id_idx ON catalog.store_items USING btree (stock_id, id);

CREATE INDEX store_items_store_id_idx ON catalog.store_items USING btree (store_id, id);

CREATE INDEX after_delivery_pending_orders_idx ON commerce.after_delivery_reviews USING btree (order_id) WHERE (acknowledged_at IS NULL);

CREATE UNIQUE INDEX checkout_attempt_one_active_per_store ON commerce.checkout_attempts USING btree (customer_person_id, ((reviewed_body ->> 'storeId'::text))) WHERE (NOT closed);

CREATE INDEX checkout_attempts_journey ON commerce.checkout_attempts USING btree (journey_id) WHERE (journey_id IS NOT NULL);

CREATE INDEX checkout_journeys_owner_latest ON commerce.checkout_journeys USING btree (customer_person_id, created_at DESC, id DESC);

CREATE INDEX operator_orders_status_id_idx ON commerce.orders USING btree (status, id DESC);

CREATE INDEX order_messages_page_idx ON commerce.order_messages USING btree (order_id, id DESC);

CREATE INDEX orders_completed_marketing_customer_idx ON commerce.orders USING btree (customer_person_id, store_id, created_at, id) WHERE (status = 'completed'::text);

CREATE INDEX orders_completed_marketing_period_idx ON commerce.orders USING btree (created_at, store_id, id) WHERE (status = 'completed'::text);

CREATE INDEX orders_customer_idx ON commerce.orders USING btree (customer_person_id, id);

CREATE INDEX orders_store_idx ON commerce.orders USING btree (store_id, id);

CREATE INDEX return_inspection_pending_orders_idx ON commerce.return_inspections USING btree (order_id) WHERE (inspected_at IS NULL);

CREATE INDEX return_inspections_review_order ON commerce.return_inspections USING btree (inspected_at DESC, order_id DESC, item_id DESC) WHERE (inspected_at IS NOT NULL);

CREATE INDEX banners_published_idx ON content.banners USING btree (sort_order, id DESC) WHERE (status = 'published'::text);

CREATE INDEX api_credentials_owner_scope_idx ON developer.api_credentials USING btree (owner_scope, state);

CREATE INDEX webhook_deliveries_status_retry_idx ON developer.webhook_deliveries USING btree (status, next_retry_at);

CREATE INDEX webhook_endpoints_owner_scope_idx ON developer.webhook_endpoints USING btree (owner_scope, state);

CREATE INDEX store_ratings_store_idx ON discovery.store_ratings USING btree (store_id);

CREATE INDEX store_reviews_pending_idx ON discovery.store_reviews USING btree (id DESC) WHERE (state = 'pending'::text);

CREATE INDEX store_reviews_published_idx ON discovery.store_reviews USING btree (id DESC) WHERE (state = 'published'::text);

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

CREATE INDEX assignment_documents_captain_idx ON fulfillment.assignment_documents USING btree (captain_person_id, id DESC);

CREATE INDEX assignment_documents_vehicle_idx ON fulfillment.assignment_documents USING btree (vehicle_id, id DESC) WHERE (vehicle_id IS NOT NULL);

CREATE UNIQUE INDEX captain_one_active_delivery_idx ON fulfillment.deliveries USING btree (captain_id) WHERE (assignment_fenced AND (captain_id IS NOT NULL) AND (stage = ANY (ARRAY['assigned'::text, 'authorized'::text, 'picked_up'::text])));

CREATE INDEX completed_captain_deliveries ON fulfillment.deliveries USING btree (captain_id, order_id DESC) WHERE (stage = 'delivered'::text);

CREATE INDEX operator_deliveries_stage_order_idx ON fulfillment.deliveries USING btree (stage, order_id DESC);

CREATE UNIQUE INDEX registered_vehicle_holds_active_vehicle_idx ON fulfillment.registered_vehicle_holds USING btree (vehicle_id) WHERE (released_at IS NULL);

CREATE INDEX registered_vehicle_holds_vehicle_idx ON fulfillment.registered_vehicle_holds USING btree (vehicle_id, id DESC);

CREATE UNIQUE INDEX registered_vehicle_identity ON fulfillment.registered_vehicles USING btree (identity_namespace, identity_reference) WHERE (identity_reference IS NOT NULL);

CREATE INDEX registered_vehicles_captain ON fulfillment.registered_vehicles USING btree (captain_person_id, id DESC);

CREATE UNIQUE INDEX shopping_group_active_request ON fulfillment.shopping_group_items USING btree (request_id) WHERE (state = ANY (ARRAY['offered'::text, 'at_hub'::text, 'release_pending'::text, 'in_transit'::text, 'return_pending'::text]));

CREATE INDEX shopping_group_finance_events ON fulfillment.shopping_group_events USING btree (id DESC) WHERE (action = ANY (ARRAY['confirm_delivery'::text, 'receive_return'::text]));

CREATE UNIQUE INDEX vehicle_assignment_active_captain_idx ON fulfillment.vehicle_assignment_reservations USING btree (captain_person_id) WHERE (released_at IS NULL);

CREATE UNIQUE INDEX vehicle_assignment_active_task_idx ON fulfillment.vehicle_assignment_reservations USING btree (kind, task_id) WHERE (released_at IS NULL);

CREATE UNIQUE INDEX vehicle_assignment_active_vehicle_idx ON fulfillment.vehicle_assignment_reservations USING btree (vehicle_id) WHERE (released_at IS NULL);

CREATE INDEX vehicle_inspection_history_captain_idx ON fulfillment.vehicle_inspection_reports USING btree (captain_person_id, reported_at DESC, id DESC);

CREATE INDEX vehicle_inspection_history_idx ON fulfillment.vehicle_inspection_reports USING btree (reported_at DESC, id DESC);

CREATE UNIQUE INDEX vehicle_safety_holds_active_captain_idx ON fulfillment.vehicle_safety_holds USING btree (captain_person_id) WHERE (released_at IS NULL);

CREATE UNIQUE INDEX customer_addresses_one_default ON geography.customer_addresses USING btree (person_id) WHERE is_default;

CREATE INDEX customer_addresses_person_idx ON geography.customer_addresses USING btree (person_id, is_default DESC, id DESC);

CREATE UNIQUE INDEX geography_city_identity ON geography.cities USING btree (country_code, lower(name));

CREATE UNIQUE INDEX geography_service_area_identity ON geography.service_areas USING btree (city_id, lower(name));

CREATE INDEX geography_service_areas_city_idx ON geography.service_areas USING btree (city_id, id);

CREATE INDEX store_staff_grants_person_idx ON identity.store_staff_grants USING btree (person_id, store_id);

CREATE INDEX branch_transfer_source_idx ON inventory.branch_transfers USING btree (stock_id, sequence_id DESC);

CREATE UNIQUE INDEX count_approvals_stock_basis ON inventory.count_approvals USING btree (((command ->> 'stock'::text)), (((command ->> 'expected'::text))::bigint) DESC);

CREATE INDEX inventory_movements_stock_idx ON inventory.movements USING btree (stock_id, id);

CREATE UNIQUE INDEX inventory_one_assembly_effect ON inventory.movements USING btree (assembly_id, stock_id) WHERE (assembly_id IS NOT NULL);

CREATE UNIQUE INDEX inventory_one_opening ON inventory.movements USING btree (stock_id) WHERE (kind = 'opening'::text);

CREATE UNIQUE INDEX inventory_one_order_effect ON inventory.movements USING btree (order_id, stock_id, kind) WHERE (order_id IS NOT NULL);

CREATE INDEX inventory_replenishment_movements ON inventory.movements USING btree (stock_id, kind, recorded_at) WHERE (kind = ANY (ARRAY['opening'::text, 'unit_recount'::text, 'consume'::text]));

CREATE INDEX inventory_replenishment_purchases ON inventory.purchase_orders USING btree (store_id, stock_id);

CREATE INDEX inventory_reservation_held_stock_idx ON inventory.reservations USING btree (stock_id) WHERE (state = 'held'::text);

CREATE INDEX inventory_reservations_recent_idx ON inventory.reservations USING btree (stock_id, recorded_at DESC, order_id DESC);

CREATE INDEX purchase_batches_store_page ON inventory.purchase_batches USING btree (store_id, created_at DESC, id DESC);

CREATE INDEX purchase_delivery_rejections_page ON inventory.purchase_delivery_rejections USING btree (order_id, recorded_at DESC, request_id DESC);

CREATE INDEX purchase_lot_store_code ON inventory.purchase_receipt_lots USING btree (store_id, lot_code, receipt_id);

CREATE INDEX purchase_order_receipts_order ON inventory.purchase_order_receipts USING btree (order_id);

CREATE INDEX purchase_orders_offer ON inventory.purchase_orders USING btree (store_id, offer_id, created_at DESC, id);

CREATE INDEX purchase_receipt_lots_identity ON inventory.purchase_receipt_lots USING btree (store_id, stock_id, lot_code);

CREATE UNIQUE INDEX stock_receipt_one_movement ON inventory.movements USING btree (receipt_id) WHERE (receipt_id IS NOT NULL);

CREATE INDEX stock_shipment_event_page ON inventory.stock_shipment_events USING btree (shipment_id, recorded_at DESC, request_id DESC);

CREATE UNIQUE INDEX stock_shipment_one_movement ON inventory.movements USING btree (shipment_event_id) WHERE (shipment_event_id IS NOT NULL);

CREATE INDEX stock_shipment_page ON inventory.stock_shipments USING btree (store_id, offer_id, created_at DESC, id DESC);

CREATE UNIQUE INDEX stock_transfer_one_movement_per_side ON inventory.movements USING btree (transfer_id, kind) WHERE (transfer_id IS NOT NULL);

CREATE UNIQUE INDEX stock_unlocated_sku ON inventory.stock USING btree (sku_id) WHERE (branch_id IS NULL);

CREATE UNIQUE INDEX supplier_store_name ON inventory.suppliers USING btree (store_id, lower(name));

CREATE INDEX supplier_store_page ON inventory.suppliers USING btree (store_id, id);

CREATE INDEX parcel_requests_captain_idx ON logistics.parcel_requests USING btree (captain_person_id, id DESC) WHERE (captain_person_id IS NOT NULL);

CREATE INDEX parcel_requests_customer_idx ON logistics.parcel_requests USING btree (customer_person_id, id DESC);

CREATE UNIQUE INDEX discovery_category_name ON merchants.discovery_categories USING btree (lower(name_ar));

CREATE UNIQUE INDEX store_branch_site ON merchants.store_branches USING btree (store_id, service_area_id, lower(address));

CREATE INDEX store_service_areas_area_idx ON merchants.store_service_areas USING btree (service_area_id, store_id);

CREATE INDEX rides_captain_idx ON mobility.rides USING btree (captain_person_id, id DESC) WHERE (captain_person_id IS NOT NULL);

CREATE INDEX rides_customer_idx ON mobility.rides USING btree (customer_person_id, id DESC);

CREATE INDEX campaigns_store_idx ON promotions.campaigns USING btree (store_id, id DESC);

CREATE INDEX coupons_store_idx ON promotions.coupons USING btree (store_id, id DESC);

CREATE INDEX order_redemptions_coupon_idx ON promotions.order_redemptions USING btree (coupon_id, redeemed_at DESC);

CREATE INDEX shopping_requests_customer_idx ON shopping.requests USING btree (customer_person_id, id DESC);

CREATE INDEX shopping_requests_state_idx ON shopping.requests USING btree (state, id DESC);

CREATE INDEX support_cases_customer_idx ON support.cases USING btree (customer_id, id DESC);

CREATE INDEX support_cases_order_idx ON support.cases USING btree (order_id, id);

CREATE INDEX support_internal_notes_page_idx ON support.internal_notes USING btree (case_id, id DESC);

CREATE INDEX support_messages_case_idx ON support.messages USING btree (case_id, id);

CREATE INDEX support_notification_history_idx ON support.notifications USING btree (customer_id, id DESC);

CREATE UNIQUE INDEX support_notification_resolution_idx ON support.notifications USING btree (case_id) WHERE (kind = 'resolved'::text);

CREATE INDEX support_notification_unread_idx ON support.notifications USING btree (customer_id, id DESC) WHERE (read_at IS NULL);

CREATE TRIGGER advance_variable_offer_terms AFTER UPDATE OF price_minor, currency, available, unit ON catalog.store_items FOR EACH ROW EXECUTE FUNCTION catalog.advance_variable_offer_terms();

CREATE TRIGGER catalogue_variant_scope BEFORE INSERT OR UPDATE OF product_id, scope_store_id ON catalog.shared_variants FOR EACH ROW EXECUTE FUNCTION catalog.set_variant_scope();

CREATE TRIGGER immutable_variable_offer_update BEFORE DELETE OR UPDATE ON catalog.variable_offer_update_receipts FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER capture_order_pack_measurement AFTER INSERT ON commerce.order_items FOR EACH ROW EXECUTE FUNCTION commerce.capture_order_pack_measurement();

CREATE TRIGGER enforce_store_city_hours BEFORE INSERT ON commerce.orders FOR EACH ROW EXECUTE FUNCTION commerce.enforce_store_city_hours();

CREATE TRIGGER enqueue_order_message AFTER INSERT ON commerce.order_messages FOR EACH ROW EXECUTE FUNCTION notifications.enqueue_order_message();

CREATE TRIGGER immutable_measured_return_receipt BEFORE DELETE OR UPDATE ON commerce.measured_return_receipts FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER immutable_order_measured_quantity BEFORE DELETE OR UPDATE ON commerce.order_measured_quantities FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER release_coupon_after_order_close AFTER UPDATE OF status ON commerce.orders FOR EACH ROW WHEN (((new.status = ANY (ARRAY['cancelled'::text, 'rejected'::text])) AND (old.status IS DISTINCT FROM new.status))) EXECUTE FUNCTION commerce.release_coupon_on_order_close();

CREATE TRIGGER confirm_captain_pay_custody AFTER INSERT ON finance.cod_custody FOR EACH ROW EXECUTE FUNCTION finance.confirm_captain_pay_custody();

CREATE TRIGGER immutable_agreement_activation BEFORE DELETE OR UPDATE ON finance.agreement_activations FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_agreement_consent BEFORE DELETE OR UPDATE ON finance.agreement_consents FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_agreement_review BEFORE DELETE OR UPDATE ON finance.agreement_reviews FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_agreement_version BEFORE DELETE OR UPDATE ON finance.store_agreement_versions FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_order_payment_attempt BEFORE DELETE OR UPDATE ON finance.order_payment_attempts FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_order_tender BEFORE DELETE OR UPDATE ON finance.order_tenders FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_order_tender_split BEFORE DELETE OR UPDATE ON finance.order_tender_splits FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_store_commission_policy_receipt BEFORE DELETE OR UPDATE ON finance.store_commission_policy_receipts FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER immutable_wallet_change_decision BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER immutable_wallet_change_request BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER immutable_wallet_change_version BEFORE DELETE OR UPDATE ON finance.synthetic_customer_wallet_versions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_earnings BEFORE DELETE OR UPDATE ON finance.synthetic_captain_earnings FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_captain_pay_assignment BEFORE DELETE OR UPDATE ON finance.synthetic_captain_pay_assignments FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_captain_pay_cutover BEFORE DELETE OR UPDATE ON finance.captain_pay_cutover FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_captain_pay_policy BEFORE DELETE OR UPDATE ON finance.synthetic_captain_pay_policies FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_captain_payout BEFORE DELETE OR UPDATE ON finance.synthetic_captain_payouts FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_payout_cancellation BEFORE DELETE OR UPDATE ON finance.synthetic_captain_payout_cancellations FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_wallet_binding BEFORE DELETE OR UPDATE ON finance.synthetic_captain_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_wallet_decision BEFORE DELETE OR UPDATE ON finance.synthetic_captain_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_wallet_request BEFORE DELETE OR UPDATE ON finance.synthetic_captain_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_captain_wallet_version BEFORE DELETE OR UPDATE ON finance.synthetic_captain_wallet_versions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_cod_source_allocation BEFORE DELETE OR UPDATE ON finance.cod_source_allocations FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_customer_wallet_owner BEFORE DELETE OR UPDATE ON finance.synthetic_customer_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_inspected_wallet_refund BEFORE DELETE OR UPDATE ON finance.inspected_wallet_refunds FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_legacy_captain_pay_resolution BEFORE DELETE OR UPDATE ON finance.legacy_captain_pay_resolutions FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_merchant_wallet_binding BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_merchant_wallet_decision BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_merchant_wallet_request BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_merchant_wallet_version BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_wallet_versions FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_partial_inspected_wallet_refund BEFORE DELETE OR UPDATE ON finance.partial_inspected_wallet_refunds FOR EACH ROW EXECUTE FUNCTION finance.preserve_agreement_evidence();

CREATE TRIGGER preserve_payout_identity BEFORE DELETE OR UPDATE ON finance.synthetic_payout_identities FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_payout BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_payouts FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_payout_cancellation BEFORE DELETE OR UPDATE ON finance.synthetic_merchant_payout_cancellations FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_payout_result BEFORE DELETE OR UPDATE ON finance.synthetic_payout_results FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_payout_review BEFORE DELETE OR UPDATE ON finance.synthetic_payout_reviews FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_proof_id BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_proof_ids FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_request_id BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_request_ids FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER preserve_synthetic_wallet_owner BEFORE DELETE OR UPDATE ON finance.synthetic_wallet_owners FOR EACH ROW EXECUTE FUNCTION finance.preserve_synthetic_wallet_change();

CREATE TRIGGER register_captain_payout BEFORE INSERT ON finance.synthetic_captain_payouts FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('captain');

CREATE TRIGGER register_captain_payout_cancel BEFORE INSERT ON finance.synthetic_captain_payout_cancellations FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('captain');

CREATE TRIGGER register_captain_wallet_owner BEFORE INSERT ON finance.synthetic_captain_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('captain');

CREATE TRIGGER register_captain_wallet_proof BEFORE INSERT ON finance.synthetic_captain_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();

CREATE TRIGGER register_captain_wallet_request BEFORE INSERT ON finance.synthetic_captain_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.register_captain_wallet_request();

CREATE TRIGGER register_customer_wallet_owner BEFORE INSERT ON finance.synthetic_customer_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('customer');

CREATE TRIGGER register_customer_wallet_proof BEFORE INSERT ON finance.synthetic_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();

CREATE TRIGGER register_customer_wallet_request BEFORE INSERT ON finance.synthetic_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_request('customer');

CREATE TRIGGER register_merchant_payout BEFORE INSERT ON finance.synthetic_merchant_payouts FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('merchant');

CREATE TRIGGER register_merchant_payout_cancel BEFORE INSERT ON finance.synthetic_merchant_payout_cancellations FOR EACH ROW EXECUTE FUNCTION finance.register_payout_identity('merchant');

CREATE TRIGGER register_merchant_wallet_owner BEFORE INSERT ON finance.synthetic_merchant_wallet_bindings FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_owner('merchant');

CREATE TRIGGER register_merchant_wallet_proof BEFORE INSERT ON finance.synthetic_merchant_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_proof();

CREATE TRIGGER register_merchant_wallet_request BEFORE INSERT ON finance.synthetic_merchant_wallet_change_requests FOR EACH ROW EXECUTE FUNCTION finance.register_synthetic_wallet_request('merchant');

CREATE TRIGGER track_captain_coverage_total AFTER INSERT OR DELETE OR UPDATE ON finance.accounts FOR EACH ROW EXECUTE FUNCTION finance.track_captain_coverage_total();

CREATE TRIGGER zz_check_captain_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_captain_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();

CREATE TRIGGER zz_check_customer_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();

CREATE TRIGGER zz_check_merchant_wallet_proof_freshness BEFORE INSERT ON finance.synthetic_merchant_wallet_change_decisions FOR EACH ROW EXECUTE FUNCTION finance.check_synthetic_wallet_proof_freshness();

CREATE TRIGGER capture_captain_pay_event AFTER INSERT ON fulfillment.events FOR EACH ROW EXECUTE FUNCTION finance.capture_captain_pay_event();

CREATE TRIGGER capture_pickup_location AFTER INSERT ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION fulfillment.capture_pickup_location();

CREATE TRIGGER clear_finished_location AFTER UPDATE OF stage, captain_id ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION fulfillment.clear_finished_location();

CREATE TRIGGER enqueue_captain_offer AFTER INSERT OR UPDATE OF stage, offer_expires_at ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION notifications.enqueue_captain_offer();

CREATE TRIGGER fence_suspended_location BEFORE UPDATE OF active ON fulfillment.captains FOR EACH ROW EXECUTE FUNCTION fulfillment.fence_suspended_location();

CREATE TRIGGER guard_captain_assignment BEFORE INSERT OR UPDATE OF captain_id, stage, assignment_fenced ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_captain_assignment();

CREATE TRIGGER guard_expired_delivery_pickup BEFORE UPDATE OF stage ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION inventory.guard_expired_delivery_pickup();

CREATE TRIGGER guard_reserved_vehicle_identity BEFORE UPDATE OF vehicle_type, plate_number, make_model ON fulfillment.registered_vehicles FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_reserved_vehicle_identity();

CREATE TRIGGER guard_vehicle_assignment_task BEFORE INSERT OR UPDATE OF stage, captain_id, reservation_id ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_vehicle_assignment_task();

CREATE TRIGGER invalidate_vehicle_document_reviews AFTER UPDATE OF vehicle_type, plate_number, make_model ON fulfillment.captain_vehicles FOR EACH ROW EXECUTE FUNCTION fulfillment.invalidate_vehicle_document_reviews();

CREATE TRIGGER lock_delivery_stock_for_count BEFORE UPDATE OF stage ON fulfillment.deliveries FOR EACH ROW EXECUTE FUNCTION inventory.lock_delivery_stock_for_count();

CREATE TRIGGER rotate_proof BEFORE UPDATE OF stage ON fulfillment.deliveries FOR EACH ROW WHEN ((old.stage <> new.stage)) EXECUTE FUNCTION fulfillment.rotate_proof();

CREATE TRIGGER sync_legacy_vehicle_registry AFTER INSERT OR UPDATE ON fulfillment.captain_vehicles FOR EACH ROW EXECUTE FUNCTION fulfillment.sync_legacy_vehicle_registry();

CREATE TRIGGER vehicle_registry_snapshot AFTER INSERT OR UPDATE ON fulfillment.registered_vehicles FOR EACH ROW EXECUTE FUNCTION fulfillment.vehicle_registry_snapshot();

CREATE TRIGGER clear_changed_address_pin BEFORE UPDATE OF address, service_area_id ON geography.customer_addresses FOR EACH ROW EXECUTE FUNCTION geography.clear_changed_address_pin();

CREATE TRIGGER remember_retired_subject AFTER DELETE ON identity.identity_links FOR EACH ROW EXECUTE FUNCTION identity.remember_retired_subject();

CREATE TRIGGER capture_purchase_kind BEFORE INSERT ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.capture_purchase_kind();

CREATE TRIGGER direct_transfer_lots AFTER INSERT ON inventory.movements FOR EACH ROW EXECUTE FUNCTION inventory.transfer_stock_lots();

CREATE TRIGGER fence_changed_reservation_lots AFTER UPDATE OF lots ON inventory.reservation_lot_allocations FOR EACH ROW EXECUTE FUNCTION inventory.fence_changed_reservation_lots();

CREATE TRIGGER fixed_pack_unit_guard BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.guard_fixed_pack_unit();

CREATE TRIGGER guard_variable_sale_unit BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.guard_variable_sale_unit();

CREATE TRIGGER immutable_measured_receipt_lot BEFORE DELETE OR UPDATE ON inventory.measured_receipt_lots FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER immutable_variable_sale_unit BEFORE DELETE OR UPDATE ON inventory.variable_sale_units FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

CREATE TRIGGER measured_receipt_lot_balance AFTER INSERT ON inventory.measured_receipt_lots FOR EACH ROW EXECUTE FUNCTION inventory.record_received_lot();

CREATE TRIGGER preserve_purchase_identity BEFORE UPDATE ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.preserve_purchase_identity();

CREATE TRIGGER purchase_receipt_lot_balance AFTER INSERT ON inventory.purchase_receipt_lots FOR EACH ROW EXECUTE FUNCTION inventory.record_received_lot();

CREATE TRIGGER purchase_unit_epoch BEFORE INSERT ON inventory.purchase_orders FOR EACH ROW EXECUTE FUNCTION inventory.capture_purchase_unit_epoch();

CREATE TRIGGER reservation_lot_allocation AFTER INSERT OR UPDATE OF state ON inventory.reservations FOR EACH ROW EXECUTE FUNCTION inventory.allocate_reservation_lots();

CREATE TRIGGER shipment_lot_allocation AFTER INSERT ON inventory.stock_shipment_events FOR EACH ROW EXECUTE FUNCTION inventory.shipment_stock_lots();

CREATE TRIGGER stock_lot_recount_guard AFTER INSERT ON inventory.movements FOR EACH ROW EXECUTE FUNCTION inventory.check_lot_recount();

CREATE TRIGGER stock_shipment_unit_guard BEFORE UPDATE OF unit ON inventory.stock FOR EACH ROW EXECUTE FUNCTION inventory.protect_shipment_unit();

CREATE TRIGGER validate_variable_sale_unit BEFORE INSERT ON inventory.variable_sale_units FOR EACH ROW EXECUTE FUNCTION inventory.validate_variable_sale_unit();

CREATE TRIGGER guard_vehicle_assignment_task BEFORE INSERT OR UPDATE OF status, captain_person_id, reservation_id ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_vehicle_assignment_task();

CREATE TRIGGER preserve_parcel_policy_version BEFORE DELETE OR UPDATE ON logistics.parcel_policy_versions FOR EACH ROW EXECUTE FUNCTION logistics.keep_parcel_policy_version();

CREATE TRIGGER rotate_parcel_handoff BEFORE UPDATE OF status ON logistics.parcel_requests FOR EACH ROW WHEN ((old.status <> new.status)) EXECUTE FUNCTION logistics.rotate_parcel_handoff();

CREATE TRIGGER snapshot_parcel_policy BEFORE INSERT ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.snapshot_parcel_policy();

CREATE TRIGGER validate_new_parcel_policy AFTER INSERT ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();

CREATE TRIGGER validate_parcel_policy_transition BEFORE UPDATE OF status, parcel_policy_version, item_type, size_class, weight_grams ON logistics.parcel_requests FOR EACH ROW EXECUTE FUNCTION logistics.check_parcel_policy();

CREATE TRIGGER clear_store_discovery_location AFTER UPDATE OF revision, stage, city, address ON merchants.store_drafts FOR EACH ROW EXECUTE FUNCTION merchants.clear_store_discovery_location();

CREATE TRIGGER store_availability_init AFTER INSERT ON merchants.stores FOR EACH ROW EXECUTE FUNCTION merchants.ensure_store_availability();

CREATE TRIGGER guard_vehicle_assignment_task BEFORE INSERT OR UPDATE OF status, captain_person_id, reservation_id ON mobility.rides FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_vehicle_assignment_task();

CREATE TRIGGER guard_shopping_custody BEFORE UPDATE OF state ON shopping.requests FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_shopping_custody();

CREATE TRIGGER support_notify_reply AFTER INSERT ON support.messages FOR EACH ROW EXECUTE FUNCTION support.notify_reply();

CREATE TRIGGER support_notify_resolution AFTER UPDATE OF state ON support.cases FOR EACH ROW EXECUTE FUNCTION support.notify_resolution();

ALTER TABLE ONLY appearance.applications
    ADD CONSTRAINT applications_app_published_revision_fkey FOREIGN KEY (app, published_revision) REFERENCES appearance.publications(app, revision);

ALTER TABLE ONLY appearance.personal
    ADD CONSTRAINT personal_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_app_fkey FOREIGN KEY (app) REFERENCES appearance.applications(app);

ALTER TABLE ONLY catalog.bundle_publication_commands
    ADD CONSTRAINT bundle_publication_commands_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY catalog.bundle_publications
    ADD CONSTRAINT bundle_publications_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY catalog.bundle_recipe_components
    ADD CONSTRAINT bundle_recipe_components_item_id_store_id_fkey FOREIGN KEY (item_id, store_id) REFERENCES catalog.store_items(id, store_id);

ALTER TABLE ONLY catalog.bundle_recipe_components
    ADD CONSTRAINT bundle_recipe_components_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY catalog.bundle_recipes
    ADD CONSTRAINT bundle_recipes_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_promotion_product_id_fkey FOREIGN KEY (promotion_product_id) REFERENCES catalog.shared_products(id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.catalogue_proposals
    ADD CONSTRAINT catalogue_proposals_variant_id_fkey FOREIGN KEY (variant_id) REFERENCES catalog.shared_variants(id);

ALTER TABLE ONLY catalog.offer_import_jobs
    ADD CONSTRAINT offer_import_jobs_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.private_offer_intents
    ADD CONSTRAINT private_offer_intents_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.private_sku_image_events
    ADD CONSTRAINT private_sku_image_events_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.private_sku_image_events
    ADD CONSTRAINT private_sku_image_events_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.product_categories
    ADD CONSTRAINT product_categories_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.product_category_events
    ADD CONSTRAINT product_category_events_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.product_category_requests
    ADD CONSTRAINT product_category_requests_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.product_category_terms
    ADD CONSTRAINT product_category_terms_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_shared_variant_id_fkey FOREIGN KEY (shared_variant_id) REFERENCES catalog.shared_variants(id);

ALTER TABLE ONLY catalog.products
    ADD CONSTRAINT products_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY catalog.shared_catalogue_events
    ADD CONSTRAINT shared_catalogue_events_product_id_fkey FOREIGN KEY (product_id) REFERENCES catalog.shared_products(id);

ALTER TABLE ONLY catalog.shared_catalogue_offer_intents
    ADD CONSTRAINT shared_catalogue_offer_intents_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.shared_catalogue_offer_intents
    ADD CONSTRAINT shared_catalogue_offer_intents_variant_id_fkey FOREIGN KEY (variant_id) REFERENCES catalog.shared_variants(id);

ALTER TABLE ONLY catalog.shared_offer_intents
    ADD CONSTRAINT shared_offer_intents_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.shared_offer_intents
    ADD CONSTRAINT shared_offer_intents_source_item_id_fkey FOREIGN KEY (source_item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.shared_products
    ADD CONSTRAINT shared_products_category_id_fkey FOREIGN KEY (category_id) REFERENCES catalog.product_categories(id);

ALTER TABLE ONLY catalog.shared_products
    ADD CONSTRAINT shared_products_scope_store_id_fkey FOREIGN KEY (scope_store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.shared_variant_images
    ADD CONSTRAINT shared_variant_images_variant_id_fkey FOREIGN KEY (variant_id) REFERENCES catalog.shared_variants(id);

ALTER TABLE ONLY catalog.shared_variants
    ADD CONSTRAINT shared_variants_product_id_fkey FOREIGN KEY (product_id) REFERENCES catalog.shared_products(id);

ALTER TABLE ONLY catalog.shared_variants
    ADD CONSTRAINT shared_variants_scope_store_id_fkey FOREIGN KEY (scope_store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY catalog.sku_gtins
    ADD CONSTRAINT sku_gtins_sku_id_store_id_fkey FOREIGN KEY (sku_id, store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY catalog.sku_images
    ADD CONSTRAINT sku_images_sku_id_store_id_fkey FOREIGN KEY (sku_id, store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_sku_scope FOREIGN KEY (sku_id, store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_item_stock_basis FOREIGN KEY (stock_id, sku_id, unit) REFERENCES inventory.stock(id, sku_id, unit) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY catalog.store_items
    ADD CONSTRAINT store_items_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY catalog.store_skus
    ADD CONSTRAINT store_skus_variant_id_store_id_fkey FOREIGN KEY (variant_id, store_id) REFERENCES catalog.variants(id, store_id);

ALTER TABLE ONLY catalog.variable_offer_terms
    ADD CONSTRAINT variable_offer_terms_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.variable_offer_update_receipts
    ADD CONSTRAINT variable_offer_update_receipts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY catalog.variable_offer_update_receipts
    ADD CONSTRAINT variable_offer_update_receipts_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY catalog.variants
    ADD CONSTRAINT variants_product_id_store_id_fkey FOREIGN KEY (product_id, store_id) REFERENCES catalog.products(id, store_id);

ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_acknowledged_by_fkey FOREIGN KEY (acknowledged_by) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.after_delivery_reviews
    ADD CONSTRAINT after_delivery_reviews_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.cash_order_confirmations
    ADD CONSTRAINT cash_order_confirmations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempt_parent_owner FOREIGN KEY (journey_id, customer_person_id) REFERENCES commerce.checkout_journeys(id, customer_person_id);

ALTER TABLE ONLY commerce.checkout_attempts
    ADD CONSTRAINT checkout_attempts_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.checkout_journeys
    ADD CONSTRAINT checkout_journeys_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.measured_return_receipts
    ADD CONSTRAINT measured_return_receipts_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_measured_quantities(order_id, item_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_item_id_catalog_stock_id_fkey FOREIGN KEY (item_id, catalog_stock_id) REFERENCES catalog.store_items(id, stock_id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_items
    ADD CONSTRAINT order_items_stock_id_catalog_stock_id_fkey FOREIGN KEY (stock_id, catalog_stock_id) REFERENCES inventory.stock(id, catalog_stock_id);

ALTER TABLE ONLY commerce.order_measured_quantities
    ADD CONSTRAINT order_measured_quantities_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.order_message_audio
    ADD CONSTRAINT order_message_audio_message_id_fkey FOREIGN KEY (message_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_message_documents
    ADD CONSTRAINT order_message_documents_message_id_fkey FOREIGN KEY (message_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_reader_id_fkey FOREIGN KEY (reader_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.order_message_reads
    ADD CONSTRAINT order_message_reads_through_id_fkey FOREIGN KEY (through_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_messages
    ADD CONSTRAINT order_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.order_pack_measurements
    ADD CONSTRAINT order_pack_measurements_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.order_pickup_locations
    ADD CONSTRAINT order_pickup_locations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.order_saved_addresses
    ADD CONSTRAINT order_saved_addresses_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_delivery_service_area_id_fkey FOREIGN KEY (delivery_service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY commerce.orders
    ADD CONSTRAINT orders_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_inspected_by_fkey FOREIGN KEY (inspected_by) REFERENCES identity.people(id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.after_delivery_reviews(order_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_order_id_item_id_fkey FOREIGN KEY (order_id, item_id) REFERENCES commerce.order_items(order_id, item_id);

ALTER TABLE ONLY commerce.return_inspections
    ADD CONSTRAINT return_inspections_received_by_fkey FOREIGN KEY (received_by) REFERENCES identity.people(id);

ALTER TABLE ONLY content.banner_image_history
    ADD CONSTRAINT banner_image_history_banner_id_fkey FOREIGN KEY (banner_id) REFERENCES content.banners(id);

ALTER TABLE ONLY developer.api_credentials
    ADD CONSTRAINT api_credentials_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY developer.grants
    ADD CONSTRAINT grants_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES identity.people(id);

ALTER TABLE ONLY developer.grants
    ADD CONSTRAINT grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY developer.scope_grants
    ADD CONSTRAINT scope_grants_person_id_capability_fkey FOREIGN KEY (person_id, capability) REFERENCES developer.grants(person_id, capability);

ALTER TABLE ONLY developer.webhook_deliveries
    ADD CONSTRAINT webhook_deliveries_endpoint_id_fkey FOREIGN KEY (endpoint_id) REFERENCES developer.webhook_endpoints(id);

ALTER TABLE ONLY developer.webhook_endpoints
    ADD CONSTRAINT webhook_endpoints_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.offer_favorites
    ADD CONSTRAINT offer_favorites_item_id_fkey FOREIGN KEY (item_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_favorites
    ADD CONSTRAINT store_favorites_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY discovery.store_ratings
    ADD CONSTRAINT store_ratings_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_decided_by_fkey FOREIGN KEY (decided_by) REFERENCES identity.people(id);

ALTER TABLE ONLY discovery.store_reviews
    ADD CONSTRAINT store_reviews_order_id_fkey FOREIGN KEY (order_id) REFERENCES discovery.store_ratings(order_id);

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

ALTER TABLE ONLY fulfillment.arrival_challenges
    ADD CONSTRAINT arrival_challenges_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.arrival_challenges
    ADD CONSTRAINT arrival_challenges_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.assignment_documents
    ADD CONSTRAINT assignment_documents_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.assignment_documents
    ADD CONSTRAINT assignment_documents_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.assignment_documents
    ADD CONSTRAINT assignment_documents_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.captain_maintenance_reminders
    ADD CONSTRAINT captain_maintenance_reminders_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.captain_vehicle_documents
    ADD CONSTRAINT captain_vehicle_documents_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.captain_vehicles
    ADD CONSTRAINT captain_vehicles_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.captains
    ADD CONSTRAINT captains_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_target_captain_id_fkey FOREIGN KEY (target_captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.deliveries
    ADD CONSTRAINT deliveries_target_vehicle_id_fkey FOREIGN KEY (target_vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_contact_case_id_fkey FOREIGN KEY (contact_case_id) REFERENCES support.cases(id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.delivery_arrivals
    ADD CONSTRAINT delivery_arrivals_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.events
    ADD CONSTRAINT events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.events
    ADD CONSTRAINT events_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.legacy_active_task_inventory
    ADD CONSTRAINT legacy_active_task_inventory_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.legacy_vehicle_hold_bindings
    ADD CONSTRAINT legacy_vehicle_hold_bindings_legacy_hold_id_fkey FOREIGN KEY (legacy_hold_id) REFERENCES fulfillment.vehicle_safety_holds(id);

ALTER TABLE ONLY fulfillment.legacy_vehicle_hold_bindings
    ADD CONSTRAINT legacy_vehicle_hold_bindings_reconciled_by_fkey FOREIGN KEY (reconciled_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.legacy_vehicle_hold_bindings
    ADD CONSTRAINT legacy_vehicle_hold_bindings_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.live_locations
    ADD CONSTRAINT live_locations_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.live_locations
    ADD CONSTRAINT live_locations_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.location_session_revocations
    ADD CONSTRAINT location_session_revocations_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.location_session_revocations
    ADD CONSTRAINT location_session_revocations_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id) ON DELETE CASCADE;

ALTER TABLE ONLY fulfillment.location_sessions
    ADD CONSTRAINT location_sessions_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.location_sessions
    ADD CONSTRAINT location_sessions_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.memberships
    ADD CONSTRAINT memberships_person_id_fkey FOREIGN KEY (person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.memberships
    ADD CONSTRAINT memberships_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY fulfillment.pickup_locations
    ADD CONSTRAINT pickup_locations_order_id_fkey FOREIGN KEY (order_id) REFERENCES fulfillment.deliveries(order_id);

ALTER TABLE ONLY fulfillment.registered_vehicle_holds
    ADD CONSTRAINT registered_vehicle_holds_placed_by_fkey FOREIGN KEY (placed_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.registered_vehicle_holds
    ADD CONSTRAINT registered_vehicle_holds_released_by_fkey FOREIGN KEY (released_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.registered_vehicle_holds
    ADD CONSTRAINT registered_vehicle_holds_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_canonical_vehicle_id_fkey FOREIGN KEY (canonical_vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_identity_namespace_fkey FOREIGN KEY (identity_namespace) REFERENCES fulfillment.vehicle_identity_authorities(namespace);

ALTER TABLE ONLY fulfillment.registered_vehicles
    ADD CONSTRAINT registered_vehicles_legacy_captain_id_fkey FOREIGN KEY (legacy_captain_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.shopping_group_commands
    ADD CONSTRAINT shopping_group_commands_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_group_events
    ADD CONSTRAINT shopping_group_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_group_events
    ADD CONSTRAINT shopping_group_events_group_id_fkey FOREIGN KEY (group_id) REFERENCES fulfillment.shopping_groups(id);

ALTER TABLE ONLY fulfillment.shopping_group_events
    ADD CONSTRAINT shopping_group_events_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY fulfillment.shopping_group_items
    ADD CONSTRAINT shopping_group_items_group_id_fkey FOREIGN KEY (group_id) REFERENCES fulfillment.shopping_groups(id);

ALTER TABLE ONLY fulfillment.shopping_group_items
    ADD CONSTRAINT shopping_group_items_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY fulfillment.shopping_group_proof_commands
    ADD CONSTRAINT shopping_group_proof_commands_actor_id_command_id_fkey FOREIGN KEY (actor_id, command_id) REFERENCES fulfillment.shopping_group_commands(actor_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_confirmed_by_fkey FOREIGN KEY (confirmed_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_group_proofs
    ADD CONSTRAINT shopping_group_proofs_group_id_request_id_fkey FOREIGN KEY (group_id, request_id) REFERENCES fulfillment.shopping_group_items(group_id, request_id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_selected_by_fkey FOREIGN KEY (selected_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_groups
    ADD CONSTRAINT shopping_groups_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.shopping_legacy_custody
    ADD CONSTRAINT shopping_legacy_custody_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.shopping_legacy_custody
    ADD CONSTRAINT shopping_legacy_custody_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY fulfillment.shopping_legacy_custody
    ADD CONSTRAINT shopping_legacy_custody_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_activation
    ADD CONSTRAINT vehicle_assignment_activation_activated_by_fkey FOREIGN KEY (activated_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_commands
    ADD CONSTRAINT vehicle_assignment_commands_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_document_reviewers
    ADD CONSTRAINT vehicle_assignment_document_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_operators
    ADD CONSTRAINT vehicle_assignment_operators_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.vehicle_assignment_reservations
    ADD CONSTRAINT vehicle_assignment_reservations_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.vehicle_document_review_history
    ADD CONSTRAINT vehicle_document_review_history_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_fuel_reports
    ADD CONSTRAINT vehicle_fuel_reports_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_fuel_reports
    ADD CONSTRAINT vehicle_fuel_reports_operator_person_id_fkey FOREIGN KEY (operator_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_inspection_reports
    ADD CONSTRAINT vehicle_inspection_reports_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_policy_publishers
    ADD CONSTRAINT vehicle_policy_publishers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_registry_commands
    ADD CONSTRAINT vehicle_registry_commands_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_registry_history
    ADD CONSTRAINT vehicle_registry_history_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.vehicle_registry_reviewers
    ADD CONSTRAINT vehicle_registry_reviewers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_registry_selections
    ADD CONSTRAINT vehicle_registry_selections_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY fulfillment.vehicle_registry_selections
    ADD CONSTRAINT vehicle_registry_selections_vehicle_id_fkey FOREIGN KEY (vehicle_id) REFERENCES fulfillment.registered_vehicles(id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captain_vehicles(captain_person_id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_placed_by_operator_id_fkey FOREIGN KEY (placed_by_operator_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_safety_holds
    ADD CONSTRAINT vehicle_safety_holds_released_by_operator_id_fkey FOREIGN KEY (released_by_operator_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_safety_officers
    ADD CONSTRAINT vehicle_safety_officers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_service_policies
    ADD CONSTRAINT vehicle_service_policies_published_by_fkey FOREIGN KEY (published_by) REFERENCES identity.people(id);

ALTER TABLE ONLY fulfillment.vehicle_service_policies
    ADD CONSTRAINT vehicle_service_policies_service_fkey FOREIGN KEY (service) REFERENCES fulfillment.vehicle_service_policy_heads(service);

ALTER TABLE ONLY geography.cities
    ADD CONSTRAINT cities_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY geography.city_operating_hours
    ADD CONSTRAINT city_operating_hours_city_id_fkey FOREIGN KEY (city_id) REFERENCES geography.cities(id) ON DELETE CASCADE;

ALTER TABLE ONLY geography.customer_addresses
    ADD CONSTRAINT customer_addresses_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY geography.customer_addresses
    ADD CONSTRAINT customer_addresses_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY geography.service_areas
    ADD CONSTRAINT service_areas_city_id_fkey FOREIGN KEY (city_id) REFERENCES geography.cities(id);

ALTER TABLE ONLY geography.service_areas
    ADD CONSTRAINT service_areas_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_access_grants
    ADD CONSTRAINT grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_access_grants
    ADD CONSTRAINT grants_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY identity.identity_links
    ADD CONSTRAINT identity_links_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY identity.store_staff_grants
    ADD CONSTRAINT store_staff_grants_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_counts
    ADD CONSTRAINT branch_counts_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_branch_stock_id_fkey FOREIGN KEY (branch_stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.branch_transfers
    ADD CONSTRAINT branch_transfers_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_output_item_id_store_id_fkey FOREIGN KEY (output_item_id, store_id) REFERENCES catalog.store_items(id, store_id);

ALTER TABLE ONLY inventory.bundle_assemblies
    ADD CONSTRAINT bundle_assemblies_recipe_id_store_id_fkey FOREIGN KEY (recipe_id, store_id) REFERENCES catalog.bundle_recipes(id, store_id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.central_counts
    ADD CONSTRAINT central_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.count_approvals
    ADD CONSTRAINT count_approvals_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.expired_hold_replacements
    ADD CONSTRAINT expired_hold_replacements_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY inventory.fixed_sale_packs
    ADD CONSTRAINT fixed_sale_packs_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_expected_movement_fkey FOREIGN KEY (expected_movement) REFERENCES inventory.movements(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.lot_counts
    ADD CONSTRAINT lot_counts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.measured_receipt_lots
    ADD CONSTRAINT measured_receipt_lots_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_assembly_id_fkey FOREIGN KEY (assembly_id) REFERENCES inventory.bundle_assemblies(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_order_id_stock_id_fkey FOREIGN KEY (order_id, stock_id) REFERENCES inventory.reservations(order_id, stock_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_shipment_event_id_fkey FOREIGN KEY (shipment_event_id) REFERENCES inventory.stock_shipment_events(request_id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.movements
    ADD CONSTRAINT movements_transfer_id_fkey FOREIGN KEY (transfer_id) REFERENCES inventory.branch_transfers(request_id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_batch_id_fkey FOREIGN KEY (batch_id) REFERENCES inventory.purchase_batches(id);

ALTER TABLE ONLY inventory.purchase_batch_lines
    ADD CONSTRAINT purchase_batch_lines_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_batches
    ADD CONSTRAINT purchase_batches_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES inventory.suppliers(id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_delivery_rejections
    ADD CONSTRAINT purchase_delivery_rejections_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_order_cancellations
    ADD CONSTRAINT purchase_order_cancellations_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_order_id_fkey FOREIGN KEY (order_id) REFERENCES inventory.purchase_orders(id);

ALTER TABLE ONLY inventory.purchase_order_receipts
    ADD CONSTRAINT purchase_order_receipts_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.stock_receipts(request_id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.purchase_orders
    ADD CONSTRAINT purchase_orders_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES inventory.suppliers(id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_receipt_id_fkey FOREIGN KEY (receipt_id) REFERENCES inventory.purchase_order_receipts(receipt_id);

ALTER TABLE ONLY inventory.purchase_receipt_lots
    ADD CONSTRAINT purchase_receipt_lots_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.reservation_lot_allocations
    ADD CONSTRAINT reservation_lot_allocations_order_id_stock_id_fkey FOREIGN KEY (order_id, stock_id) REFERENCES inventory.reservations(order_id, stock_id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY inventory.reservations
    ADD CONSTRAINT reservations_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.shipment_lot_balances
    ADD CONSTRAINT shipment_lot_balances_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES inventory.stock_shipments(id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_branch_store_id_branch_id_fkey FOREIGN KEY (branch_store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.stock_lot_adjustments
    ADD CONSTRAINT stock_lot_adjustments_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_lot_id_fkey FOREIGN KEY (lot_id) REFERENCES inventory.stock_lots(id);

ALTER TABLE ONLY inventory.stock_lot_balances
    ADD CONSTRAINT stock_lot_balances_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_lots
    ADD CONSTRAINT stock_lots_root_stock_id_fkey FOREIGN KEY (root_stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_parent_stock_id_sku_id_unit_fkey FOREIGN KEY (parent_stock_id, sku_id, unit) REFERENCES inventory.stock(id, sku_id, unit);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.stock_receipts
    ADD CONSTRAINT stock_receipts_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_shipment_events
    ADD CONSTRAINT stock_shipment_events_shipment_id_fkey FOREIGN KEY (shipment_id) REFERENCES inventory.stock_shipments(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES catalog.store_items(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY inventory.stock_shipments
    ADD CONSTRAINT stock_shipments_store_id_branch_id_fkey FOREIGN KEY (store_id, branch_id) REFERENCES merchants.store_branches(store_id, id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_sku_id_branch_store_id_fkey FOREIGN KEY (sku_id, branch_store_id) REFERENCES catalog.store_skus(id, store_id);

ALTER TABLE ONLY inventory.stock
    ADD CONSTRAINT stock_sku_scope FOREIGN KEY (sku_id) REFERENCES catalog.store_skus(id);

ALTER TABLE ONLY inventory.suppliers
    ADD CONSTRAINT suppliers_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY inventory.variable_sale_units
    ADD CONSTRAINT variable_sale_units_stock_id_fkey FOREIGN KEY (stock_id) REFERENCES inventory.stock(id);

ALTER TABLE ONLY logistics.parcel_policy_head
    ADD CONSTRAINT parcel_policy_head_version_fkey FOREIGN KEY (version) REFERENCES logistics.parcel_policy_versions(version);

ALTER TABLE ONLY logistics.parcel_policy_versions
    ADD CONSTRAINT parcel_policy_versions_published_by_fkey FOREIGN KEY (published_by) REFERENCES identity.people(id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_parcel_policy_version_fkey FOREIGN KEY (parcel_policy_version) REFERENCES logistics.parcel_policy_versions(version);

ALTER TABLE ONLY logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);

ALTER TABLE ONLY merchants.store_appearance
    ADD CONSTRAINT appearance_publication_fk FOREIGN KEY (store_id, published_revision) REFERENCES merchants.store_appearance_publications(store_id, revision);

ALTER TABLE ONLY merchants.discovery_category_events
    ADD CONSTRAINT discovery_category_events_category_id_fkey FOREIGN KEY (category_id) REFERENCES merchants.discovery_categories(id);

ALTER TABLE ONLY merchants.discovery_category_events
    ADD CONSTRAINT discovery_category_events_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY merchants.merchants
    ADD CONSTRAINT merchants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY merchants.store_appearance_publications
    ADD CONSTRAINT store_appearance_publications_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY merchants.store_appearance_publications
    ADD CONSTRAINT store_appearance_publications_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_appearance(store_id);

ALTER TABLE ONLY merchants.store_appearance
    ADD CONSTRAINT store_appearance_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_availability
    ADD CONSTRAINT store_availability_platform_city_id_fkey FOREIGN KEY (platform_city_id) REFERENCES geography.cities(id);

ALTER TABLE ONLY merchants.store_availability
    ADD CONSTRAINT store_availability_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id) ON DELETE CASCADE;

ALTER TABLE ONLY merchants.store_branches
    ADD CONSTRAINT store_branches_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY merchants.store_branches
    ADD CONSTRAINT store_branches_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_discovery_locations
    ADD CONSTRAINT store_discovery_locations_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_category_id_fkey FOREIGN KEY (category_id) REFERENCES merchants.discovery_categories(id);

ALTER TABLE ONLY merchants.store_drafts
    ADD CONSTRAINT store_drafts_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_media_assets
    ADD CONSTRAINT store_media_assets_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_media_attestations
    ADD CONSTRAINT store_media_attestations_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY merchants.store_media_attestations
    ADD CONSTRAINT store_media_attestations_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_media_publications
    ADD CONSTRAINT store_media_publications_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY merchants.store_media_publications
    ADD CONSTRAINT store_media_publications_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_media(store_id);

ALTER TABLE ONLY merchants.store_media
    ADD CONSTRAINT store_media_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_owners(store_id);

ALTER TABLE ONLY merchants.store_media
    ADD CONSTRAINT store_media_store_id_published_revision_fkey FOREIGN KEY (store_id, published_revision) REFERENCES merchants.store_media_publications(store_id, revision);

ALTER TABLE ONLY merchants.store_owners
    ADD CONSTRAINT store_owners_merchant_id_fkey FOREIGN KEY (merchant_id) REFERENCES merchants.merchants(id);

ALTER TABLE ONLY merchants.store_owners
    ADD CONSTRAINT store_owners_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY merchants.store_schedule_closures
    ADD CONSTRAINT store_schedule_closures_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_availability(store_id) ON DELETE CASCADE;

ALTER TABLE ONLY merchants.store_service_areas
    ADD CONSTRAINT store_service_areas_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY merchants.store_service_areas
    ADD CONSTRAINT store_service_areas_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.store_availability(store_id) ON DELETE CASCADE;

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_captain_person_id_fkey FOREIGN KEY (captain_person_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY mobility.rides
    ADD CONSTRAINT rides_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES fulfillment.vehicle_assignment_reservations(id);

ALTER TABLE ONLY notifications.address_arrival_bells
    ADD CONSTRAINT address_arrival_bells_address_id_fkey FOREIGN KEY (address_id) REFERENCES geography.customer_addresses(id) ON DELETE CASCADE;

ALTER TABLE ONLY notifications.android_devices
    ADD CONSTRAINT android_devices_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_installation_id_fkey FOREIGN KEY (installation_id) REFERENCES notifications.android_devices(installation_id) ON DELETE CASCADE;

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_message_id_fkey FOREIGN KEY (message_id) REFERENCES commerce.order_messages(id);

ALTER TABLE ONLY notifications.order_push_queue
    ADD CONSTRAINT order_push_queue_offer_order_id_fkey FOREIGN KEY (offer_order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY operators.operators
    ADD CONSTRAINT operators_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES promotions.coupons(id);

ALTER TABLE ONLY promotions.campaigns
    ADD CONSTRAINT campaigns_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY promotions.coupons
    ADD CONSTRAINT coupons_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES promotions.coupons(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

ALTER TABLE ONLY promotions.order_redemptions
    ADD CONSTRAINT order_redemptions_store_id_fkey FOREIGN KEY (store_id) REFERENCES merchants.stores(id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_city_id_fkey FOREIGN KEY (city_id) REFERENCES geography.cities(id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.delivery_destinations
    ADD CONSTRAINT delivery_destinations_service_area_id_fkey FOREIGN KEY (service_area_id) REFERENCES geography.service_areas(id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.grants
    ADD CONSTRAINT grants_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_received_by_fkey FOREIGN KEY (received_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT hub_receipts_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_hub_receipt_id_fkey FOREIGN KEY (hub_receipt_id) REFERENCES shopping.hub_receipts(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_purchase_attempt_id_fkey FOREIGN KEY (purchase_attempt_id) REFERENCES shopping.purchase_attempts(id);

ALTER TABLE ONLY shopping.legacy_hub_attestations
    ADD CONSTRAINT legacy_hub_attestations_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT purchase_attempts_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_attempt_id_fkey FOREIGN KEY (attempt_id) REFERENCES shopping.purchase_attempts(id);

ALTER TABLE ONLY shopping.purchase_events
    ADD CONSTRAINT purchase_events_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_created_by_fkey FOREIGN KEY (created_by) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_destination_request_id_fkey FOREIGN KEY (destination_request_id) REFERENCES shopping.delivery_destinations(request_id);

ALTER TABLE ONLY shopping.quotes
    ADD CONSTRAINT quotes_request_id_fkey FOREIGN KEY (request_id) REFERENCES shopping.requests(id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_customer_person_id_fkey FOREIGN KEY (customer_person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.requests
    ADD CONSTRAINT requests_site_id_fkey FOREIGN KEY (site_id) REFERENCES shopping.sites(id);

ALTER TABLE ONLY shopping.purchase_attempts
    ADD CONSTRAINT shopping_purchase_quote FOREIGN KEY (request_id, quote_revision) REFERENCES shopping.quotes(request_id, revision);

ALTER TABLE ONLY shopping.hub_receipts
    ADD CONSTRAINT shopping_receipt_attempt FOREIGN KEY (request_id, purchase_attempt_id) REFERENCES shopping.purchase_attempts(request_id, id);

ALTER TABLE ONLY shopping.site_publishers
    ADD CONSTRAINT site_publishers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_publisher_id_fkey FOREIGN KEY (publisher_id) REFERENCES identity.people(id);

ALTER TABLE ONLY shopping.site_revisions
    ADD CONSTRAINT site_revisions_site_id_fkey FOREIGN KEY (site_id) REFERENCES shopping.sites(id);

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
