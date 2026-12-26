-- +goose Up
-- Search indexing is an independent publication preference. Existing Stores
-- remain unindexed until their owner explicitly enables it.
ALTER TABLE merchants.store_drafts
 ADD COLUMN search_indexing_enabled boolean NOT NULL DEFAULT false,
 ADD COLUMN search_indexing_revision bigint NOT NULL DEFAULT 1 CHECK (search_indexing_revision>0);

CREATE VIEW merchants.search_indexable_stores AS
 SELECT p.id FROM merchants.direct_stores p
 JOIN merchants.store_drafts d ON d.store_id=p.id
 WHERE d.search_indexing_enabled;
GRANT SELECT ON merchants.search_indexable_stores TO scope_runtime;

-- Both preferences use the same owner scope, without depending on either
-- preference being enabled.
CREATE VIEW merchants.owner_store_publication_settings AS
 SELECT l.provider_subject,d.store_id,d.marketplace_consent,d.consent_revision,
  d.search_indexing_enabled,d.search_indexing_revision
 FROM merchants.store_drafts d
 JOIN merchants.store_owners o ON o.store_id=d.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=d.store_id AND g.revoked_at IS NULL
 WHERE d.stage IN ('draft','submitted','published');
GRANT SELECT ON merchants.owner_store_publication_settings TO scope_runtime;
CREATE OR REPLACE VIEW merchants.owner_marketplace_consent AS
 SELECT provider_subject,store_id,marketplace_consent,consent_revision
 FROM merchants.owner_store_publication_settings;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_search_indexing(subject uuid,target bigint,expected bigint,enabled boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE current_revision bigint; current_enabled boolean;
BEGIN
 IF expected IS NULL OR expected<1 OR enabled IS NULL THEN RETURN -1; END IF;
 PERFORM 1 FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target AND l.provider_subject=subject
 FOR UPDATE OF o FOR SHARE OF m,l,g;
 IF NOT FOUND THEN RETURN 0; END IF;
 SELECT search_indexing_revision,search_indexing_enabled INTO current_revision,current_enabled
 FROM merchants.store_drafts WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF current_revision<>expected THEN
  IF current_revision-1=expected AND current_enabled=enabled THEN RETURN current_revision; END IF;
  RETURN -1;
 END IF;
 IF current_enabled=enabled THEN RETURN current_revision; END IF;
 IF current_revision=9223372036854775807 THEN RETURN -1; END IF;
 UPDATE merchants.store_drafts SET search_indexing_enabled=enabled,search_indexing_revision=current_revision+1
 WHERE store_id=target;
 RETURN current_revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_search_indexing(uuid,bigint,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_store_search_indexing(uuid,bigint,bigint,boolean) TO scope_runtime;

-- +goose Down
-- +goose StatementBegin
DO $$
BEGIN
 IF EXISTS(SELECT FROM merchants.store_drafts WHERE search_indexing_revision<>1) THEN
  RAISE EXCEPTION 'search indexing rollback requires a reviewed data recovery migration';
 END IF;
END;
$$;
-- +goose StatementEnd
DROP FUNCTION merchants.set_store_search_indexing(uuid,bigint,bigint,boolean);
CREATE OR REPLACE VIEW merchants.owner_marketplace_consent AS
 SELECT l.provider_subject,d.store_id,d.marketplace_consent,d.consent_revision
 FROM merchants.store_drafts d
 JOIN merchants.store_owners o ON o.store_id=d.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=d.store_id AND g.revoked_at IS NULL
 WHERE d.stage IN ('draft','submitted','published');
DROP VIEW merchants.owner_store_publication_settings;
DROP VIEW merchants.search_indexable_stores;
ALTER TABLE merchants.store_drafts DROP COLUMN search_indexing_revision, DROP COLUMN search_indexing_enabled;
