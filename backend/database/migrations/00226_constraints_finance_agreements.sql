-- +goose Up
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

ALTER TABLE ONLY finance.order_commission_terms
    ADD CONSTRAINT order_commission_terms_pkey PRIMARY KEY (order_id);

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

CREATE INDEX store_commission_policy_receipts_store_id_result_revision_idx ON finance.store_commission_policy_receipts USING btree (store_id, result_revision);
