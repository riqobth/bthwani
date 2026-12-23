-- +goose Up
-- Retain historical Operator decisions without using them for discovery.
ALTER TABLE merchants.store_drafts RENAME COLUMN marketplace_eligible TO legacy_marketplace_eligible;
ALTER TABLE merchants.store_drafts ALTER COLUMN legacy_marketplace_eligible DROP DEFAULT,
 ALTER COLUMN legacy_marketplace_eligible DROP NOT NULL;
ALTER TABLE merchants.store_drafts
 ADD COLUMN marketplace_consent boolean,
 ADD COLUMN consent_revision bigint NOT NULL DEFAULT 1 CHECK (consent_revision>0);

CREATE OR REPLACE VIEW merchants.published_stores AS
 SELECT p.* FROM merchants.direct_stores p JOIN merchants.store_drafts d
 ON d.store_id=p.id AND d.marketplace_consent IS TRUE;

-- Direct Store pickup remains available independently of marketplace discovery.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.public_pickup_locations(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(p.location ORDER BY p.location->>'name',p.id),'[]'::jsonb)
 FROM merchants.available_pickup_branches p
 JOIN merchants.direct_stores s ON s.id=p.store_id AND s.pickup_enabled
 WHERE p.store_id=target;
$$;
-- +goose StatementEnd

CREATE VIEW merchants.owner_marketplace_consent AS
 SELECT l.provider_subject,d.store_id,d.marketplace_consent,d.consent_revision
 FROM merchants.store_drafts d
 JOIN merchants.store_owners o ON o.store_id=d.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=d.store_id AND g.revoked_at IS NULL
 WHERE d.stage IN ('draft','submitted','published');
GRANT SELECT ON merchants.owner_marketplace_consent TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_marketplace_consent(subject uuid,target bigint,expected bigint,allowed boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE current_revision bigint; current_consent boolean;
BEGIN
 IF expected IS NULL OR expected<1 OR allowed IS NULL THEN RETURN -1; END IF;
 PERFORM 1 FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target AND l.provider_subject=subject
 FOR UPDATE OF o FOR SHARE OF m,l,g;
 IF NOT FOUND THEN RETURN 0; END IF;
 SELECT consent_revision,marketplace_consent INTO current_revision,current_consent
 FROM merchants.store_drafts WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF current_revision<>expected THEN
  IF current_revision-1=expected AND current_consent IS NOT DISTINCT FROM allowed THEN RETURN current_revision; END IF;
  RETURN -1;
 END IF;
 IF current_consent IS NOT DISTINCT FROM allowed THEN RETURN current_revision; END IF;
 IF current_revision=9223372036854775807 THEN RETURN -1; END IF;
 UPDATE merchants.store_drafts SET marketplace_consent=allowed,consent_revision=consent_revision+1 WHERE store_id=target;
 RETURN current_revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_marketplace_consent(uuid,bigint,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_marketplace_consent(uuid,bigint,bigint,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    current_draft merchants.store_drafts%ROWTYPE;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF decision NOT IN ('publish', 'return_to_draft') OR (decision = 'return_to_draft' AND btrim(note) = '') THEN
        RETURN -1;
    END IF;

    SELECT d.* INTO current_draft
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target
    FOR UPDATE OF d;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_draft.revision <> expected THEN
        IF current_draft.revision - 1 = expected AND
           ((decision = 'publish' AND current_draft.stage = 'published') OR
            (decision = 'return_to_draft' AND current_draft.stage = 'draft')) AND
           current_draft.review_note = note
        THEN
            RETURN current_draft.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_draft.stage <> 'submitted' THEN
        RETURN -1;
    END IF;

    IF decision = 'publish' THEN
        UPDATE merchants.store_drafts
        SET stage = 'published', published_at = now(), review_note = note, revision = revision + 1
        WHERE store_id = target;
    ELSE
        UPDATE merchants.store_drafts
        SET stage = 'draft', published_at = NULL, review_note = note, revision = revision + 1
        WHERE store_id = target;
    END IF;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose Down
-- Reverting would discard consent evidence or expose unconsented Stores.
-- Require a separately reviewed recovery migration for populated data.
-- +goose StatementBegin
DO $$
BEGIN
 IF EXISTS(SELECT FROM merchants.store_drafts WHERE marketplace_consent IS NOT NULL
           OR stage='published') THEN
  RAISE EXCEPTION 'marketplace consent rollback requires a reviewed data recovery migration';
 END IF;
END;
$$;
-- +goose StatementEnd
ALTER TABLE merchants.store_drafts ALTER COLUMN legacy_marketplace_eligible SET DEFAULT true;
UPDATE merchants.store_drafts SET legacy_marketplace_eligible=true WHERE legacy_marketplace_eligible IS NULL;
ALTER TABLE merchants.store_drafts ALTER COLUMN legacy_marketplace_eligible SET NOT NULL;
ALTER TABLE merchants.store_drafts RENAME COLUMN legacy_marketplace_eligible TO marketplace_eligible;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    current_draft merchants.store_drafts%ROWTYPE;
BEGIN
    SELECT o.id INTO op_id
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF decision NOT IN ('publish', 'publish_direct', 'return_to_draft') OR (decision = 'return_to_draft' AND btrim(note) = '') THEN
        RETURN -1;
    END IF;

    SELECT d.* INTO current_draft
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target
    FOR UPDATE OF d;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_draft.revision <> expected THEN
        IF current_draft.revision - 1 = expected AND
           ((decision IN ('publish', 'publish_direct') AND current_draft.stage = 'published'
             AND current_draft.marketplace_eligible = (decision = 'publish')) OR
            (decision = 'return_to_draft' AND current_draft.stage = 'draft')) AND
           current_draft.review_note = note
        THEN
            RETURN current_draft.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_draft.stage <> 'submitted' THEN
        RETURN -1;
    END IF;

    IF decision IN ('publish', 'publish_direct') THEN
        UPDATE merchants.store_drafts
        SET stage = 'published', published_at = now(), review_note = note, revision = revision + 1,
            marketplace_eligible = (decision = 'publish')
        WHERE store_id = target;
    ELSE
        UPDATE merchants.store_drafts
        SET stage = 'draft', published_at = NULL, review_note = note, revision = revision + 1
        WHERE store_id = target;
    END IF;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.public_pickup_locations(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(p.location ORDER BY p.location->>'name',p.id),'[]'::jsonb)
 FROM merchants.available_pickup_branches p
 JOIN merchants.published_stores s ON s.id=p.store_id AND s.pickup_enabled
 WHERE p.store_id=target;
$$;
-- +goose StatementEnd
CREATE OR REPLACE VIEW merchants.published_stores AS
 SELECT p.* FROM merchants.direct_stores p JOIN merchants.store_drafts d
 ON d.store_id=p.id AND d.marketplace_eligible;
DROP FUNCTION merchants.set_marketplace_consent(uuid,bigint,bigint,boolean);
DROP VIEW merchants.owner_marketplace_consent;
ALTER TABLE merchants.store_drafts DROP COLUMN consent_revision,DROP COLUMN marketplace_consent;
