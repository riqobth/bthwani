-- +goose Up
CREATE SCHEMA operators;
CREATE TABLE operators.operators (
    id bigint PRIMARY KEY,
    person_id bigint NOT NULL UNIQUE REFERENCES scope_probe.people(id),
    state text NOT NULL CHECK (state IN ('active', 'suspended'))
);
GRANT USAGE ON SCHEMA operators TO scope_runtime;
GRANT SELECT ON operators.operators TO scope_runtime;

ALTER TABLE merchants.store_drafts
    DROP CONSTRAINT store_drafts_stage_check,
    ADD CONSTRAINT store_drafts_stage_check CHECK (stage IN ('draft', 'submitted', 'published')),
    ADD COLUMN review_note text NOT NULL DEFAULT '' CHECK (char_length(review_note) <= 240),
    ADD COLUMN published_at timestamptz NULL,
    ADD CONSTRAINT published_stage_has_timestamp CHECK ((stage = 'published') = (published_at IS NOT NULL));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.save_draft(subject uuid, target bigint, expected bigint,
 display_name text, new_city text, new_address text, new_activity text, new_stage text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
 current_profile merchants.owner_drafts%ROWTYPE;
BEGIN
 SELECT * INTO current_profile FROM merchants.owner_drafts
 WHERE provider_subject=subject AND id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 IF current_profile.revision <> expected THEN
   -- A lost response may be replayed only against its immediate, identical result.
   IF current_profile.revision-1=expected AND
    (current_profile.name,current_profile.city,current_profile.address,current_profile.activity,current_profile.stage)
     = (display_name,new_city,new_address,new_activity,new_stage)
   THEN RETURN current_profile.revision; END IF;
   RETURN -1;
 END IF;
 IF current_profile.stage = 'published' THEN RETURN -1; END IF;
 IF current_profile.stage='submitted' AND
    (new_stage <> 'draft' OR
     (current_profile.name,current_profile.city,current_profile.address,current_profile.activity)
      <> (display_name,new_city,new_address,new_activity))
 THEN RETURN -1; END IF;
 UPDATE scope_probe.stores SET name=display_name WHERE id=target;
 UPDATE merchants.store_drafts SET city=new_city,address=new_address,activity=new_activity,
     stage=new_stage,review_note='',revision=revision+1 WHERE store_id=target;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd

CREATE VIEW operators.submitted_stores AS
    SELECT s.id, s.name, d.city, d.address, d.activity, d.stage, d.revision, d.review_note
    FROM merchants.store_drafts d
    JOIN scope_probe.stores s ON s.id = d.store_id
    JOIN merchants.store_owners o ON o.store_id = s.id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    WHERE d.stage = 'submitted';
GRANT SELECT ON operators.submitted_stores TO scope_runtime;

CREATE VIEW operators.reviewable_stores AS
    SELECT s.id, s.name, d.city, d.address, d.activity, d.stage, d.revision, d.review_note
    FROM merchants.store_drafts d
    JOIN scope_probe.stores s ON s.id = d.store_id
    JOIN merchants.store_owners o ON o.store_id = s.id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active';
GRANT SELECT ON operators.reviewable_stores TO scope_runtime;

CREATE VIEW merchants.published_stores AS
    SELECT s.id, s.name, d.city, d.address, d.activity
    FROM merchants.store_drafts d
    JOIN scope_probe.stores s ON s.id = d.store_id
    JOIN merchants.store_owners o ON o.store_id = s.id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    WHERE d.stage = 'published';
GRANT SELECT ON merchants.published_stores TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.review_submission(operator_subject uuid, target bigint, expected bigint, decision text, note text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
    current_draft merchants.store_drafts%ROWTYPE;
BEGIN
    SELECT o.id INTO op_id
    FROM scope_probe.identity_links l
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
REVOKE ALL ON FUNCTION merchants.review_submission(uuid,bigint,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.review_submission(uuid,bigint,bigint,text,text) TO scope_runtime;
