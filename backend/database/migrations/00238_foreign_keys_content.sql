-- +goose Up
ALTER TABLE ONLY content.banner_image_history
    ADD CONSTRAINT banner_image_history_banner_id_fkey FOREIGN KEY (banner_id) REFERENCES content.banners(id);
