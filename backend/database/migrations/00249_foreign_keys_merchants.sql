-- +goose Up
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
