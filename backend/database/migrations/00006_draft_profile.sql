-- +goose Up
ALTER TABLE merchants.store_drafts
 ADD COLUMN city text NOT NULL DEFAULT '' CHECK (char_length(city) <= 80),
 ADD COLUMN address text NOT NULL DEFAULT '' CHECK (char_length(address) <= 240),
 ADD COLUMN activity text NOT NULL DEFAULT '' CHECK (char_length(activity) <= 80),
 ADD COLUMN stage text NOT NULL DEFAULT 'draft' CHECK (stage IN ('draft','submitted')),
 ADD COLUMN revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
 ADD CONSTRAINT submitted_profile_complete CHECK (
   stage = 'draft' OR (btrim(city) <> '' AND btrim(address) <> '' AND btrim(activity) <> '')
 );

-- A read grant alone does not authorize access to the private draft.
CREATE VIEW merchants.owner_drafts AS
 SELECT l.provider_subject, s.id, s.name, d.city, d.address, d.activity, d.stage, d.revision
 FROM merchants.store_drafts d
 JOIN scope_probe.stores s ON s.id=d.store_id
 JOIN merchants.store_owners o ON o.store_id=s.id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN scope_probe.identity_links l ON l.person_id=m.person_id
 JOIN scope_probe.grants g ON g.store_id=s.id AND g.person_id=m.person_id AND g.revoked_at IS NULL;
GRANT SELECT ON merchants.owner_drafts TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.save_draft(subject uuid, target bigint, expected bigint,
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
 IF current_profile.stage='submitted' AND
    (new_stage <> 'draft' OR
     (current_profile.name,current_profile.city,current_profile.address,current_profile.activity)
      <> (display_name,new_city,new_address,new_activity))
 THEN RETURN -1; END IF;
 UPDATE scope_probe.stores SET name=display_name WHERE id=target;
 UPDATE merchants.store_drafts SET city=new_city,address=new_address,activity=new_activity,
     stage=new_stage,revision=revision+1 WHERE store_id=target;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.save_draft(uuid,bigint,bigint,text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.save_draft(uuid,bigint,bigint,text,text,text,text,text) TO scope_runtime;
