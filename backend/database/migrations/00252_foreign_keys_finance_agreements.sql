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

ALTER TABLE ONLY finance.order_commission_terms
    ADD CONSTRAINT order_commission_terms_agreement_version_id_commission_bps_fkey FOREIGN KEY (agreement_version_id, commission_bps) REFERENCES finance.store_agreement_versions(id, commission_bps);

ALTER TABLE ONLY finance.order_commission_terms
    ADD CONSTRAINT order_commission_terms_agreement_version_id_fkey FOREIGN KEY (agreement_version_id) REFERENCES finance.agreement_activations(version_id);

ALTER TABLE ONLY finance.order_commission_terms
    ADD CONSTRAINT order_commission_terms_order_id_fkey FOREIGN KEY (order_id) REFERENCES commerce.orders(id);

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
