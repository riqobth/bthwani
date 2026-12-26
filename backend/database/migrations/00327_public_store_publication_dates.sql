-- +goose Up
-- Publication time is public only for Stores already eligible for direct reads.
CREATE VIEW merchants.public_store_publication_dates AS
 SELECT p.id,d.published_at
 FROM merchants.direct_stores p JOIN merchants.store_drafts d ON d.store_id=p.id
 WHERE d.stage='published';
REVOKE ALL ON merchants.public_store_publication_dates FROM PUBLIC;
GRANT SELECT ON merchants.public_store_publication_dates TO scope_runtime;

-- +goose Down
DROP VIEW merchants.public_store_publication_dates;
