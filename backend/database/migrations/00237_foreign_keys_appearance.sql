-- +goose Up
ALTER TABLE ONLY appearance.applications
    ADD CONSTRAINT applications_app_published_revision_fkey FOREIGN KEY (app, published_revision) REFERENCES appearance.publications(app, revision);

ALTER TABLE ONLY appearance.personal
    ADD CONSTRAINT personal_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_actor_fkey FOREIGN KEY (actor) REFERENCES identity.people(id);

ALTER TABLE ONLY appearance.publications
    ADD CONSTRAINT publications_app_fkey FOREIGN KEY (app) REFERENCES appearance.applications(app);
