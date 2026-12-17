-- +goose Up
-- Existing publications remain discoverable. Direct-only publication requires
-- an explicit authorized decision; it never implies different stock or orders.
ALTER TABLE merchants.store_drafts ADD COLUMN marketplace_eligible boolean NOT NULL DEFAULT true;

-- Preserve the previous API view name as the market listing. During rollback
-- a direct-only Store may temporarily be unavailable but never listed publicly.
ALTER VIEW merchants.published_stores RENAME TO direct_stores;
CREATE VIEW merchants.published_stores AS
    SELECT p.* FROM merchants.direct_stores p
    JOIN merchants.store_drafts d ON d.store_id=p.id AND d.marketplace_eligible;
GRANT SELECT ON merchants.published_stores TO scope_runtime;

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
