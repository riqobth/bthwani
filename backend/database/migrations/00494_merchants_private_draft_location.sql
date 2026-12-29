-- +goose Up
ALTER TABLE merchants.store_drafts
 ADD COLUMN draft_latitude double precision,
 ADD COLUMN draft_longitude double precision,
 ADD COLUMN publish_location boolean NOT NULL DEFAULT false,
 ADD COLUMN location_consent_by bigint REFERENCES identity.people(id),
 ADD COLUMN location_consent_at timestamptz,
 ADD CONSTRAINT draft_location_pair CHECK (
  (draft_latitude IS NULL AND draft_longitude IS NULL) OR
  (draft_latitude IS NOT NULL AND draft_longitude IS NOT NULL AND
   draft_latitude BETWEEN -90 AND 90 AND draft_longitude BETWEEN -180 AND 180)),
 ADD CONSTRAINT draft_location_consent CHECK (
  (NOT publish_location AND location_consent_by IS NULL AND location_consent_at IS NULL) OR
  (publish_location AND draft_latitude IS NOT NULL AND draft_longitude IS NOT NULL AND
   location_consent_by IS NOT NULL AND location_consent_at IS NOT NULL));

-- +goose StatementBegin
CREATE FUNCTION merchants.save_draft_location_profile(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text, lat double precision, lon double precision, consent boolean) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE d merchants.store_drafts%ROWTYPE; actor bigint; next_revision bigint;
BEGIN
 IF consent IS NULL OR NOT ((lat IS NULL AND lon IS NULL) OR
  (lat IS NOT NULL AND lon IS NOT NULL AND lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))
  OR (consent AND (new_stage<>'submitted' OR lat IS NULL))
 THEN RETURN -3; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target AND l.provider_subject=subject
 FOR UPDATE OF o FOR SHARE OF m,l,g;
 IF NOT FOUND THEN RETURN 0; END IF;
 SELECT * INTO d FROM merchants.store_drafts WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 next_revision:=merchants.save_categorized_draft(subject,target,expected,display_name,new_city,new_address,category,new_stage);
 IF next_revision<0 THEN RETURN next_revision; END IF;
 -- Replays must include the private location and consent.
 IF d.revision<>expected THEN
  IF next_revision=d.revision AND (d.draft_latitude,d.draft_longitude,d.publish_location)
   IS NOT DISTINCT FROM (lat,lon,consent) THEN RETURN next_revision; END IF;
  RETURN -1;
 END IF;
 UPDATE merchants.store_drafts SET draft_latitude=lat,draft_longitude=lon,publish_location=consent,
  location_consent_by=CASE WHEN consent THEN actor END,
  location_consent_at=CASE WHEN consent THEN clock_timestamp() END
 WHERE store_id=target;
 RETURN next_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.save_draft_location_profile(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text, lat double precision, lon double precision, consent boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.save_draft_location_profile(subject uuid, target bigint, expected bigint, display_name text, new_city text, new_address text, category bigint, new_stage text, lat double precision, lon double precision, consent boolean) TO scope_runtime;




-- +goose StatementBegin
CREATE FUNCTION merchants.review_submission_with_location(operator_subject uuid, target bigint, expected bigint, decision text, note text) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE d merchants.store_drafts%ROWTYPE; next_revision bigint;
BEGIN
 PERFORM 1 FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=operator_subject FOR SHARE OF o,l;
 IF NOT FOUND THEN RETURN -2; END IF;
 SELECT * INTO d FROM merchants.store_drafts WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN 0; END IF;
 next_revision:=merchants.review_submission(operator_subject,target,expected,decision,note);
 IF next_revision<0 THEN RETURN next_revision; END IF;
 IF d.stage='submitted' AND d.revision=expected AND next_revision=expected+1 THEN
  IF decision='publish' AND d.publish_location THEN
   INSERT INTO merchants.store_discovery_locations(store_id,profile_revision,revision,latitude,longitude,previously_published)
   VALUES(target,next_revision,1,d.draft_latitude,d.draft_longitude,true)
   ON CONFLICT(store_id) DO NOTHING;
   IF NOT FOUND THEN RAISE EXCEPTION 'location already exists'; END IF;
  ELSIF decision='return_to_draft' THEN
   UPDATE merchants.store_drafts SET publish_location=false,location_consent_by=NULL,location_consent_at=NULL WHERE store_id=target;
  END IF;
 END IF;
 RETURN next_revision;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.review_submission_with_location(operator_subject uuid, target bigint, expected bigint, decision text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.review_submission_with_location(operator_subject uuid, target bigint, expected bigint, decision text, note text) TO scope_runtime;



CREATE OR REPLACE VIEW merchants.owner_drafts AS
 SELECT l.provider_subject,
    s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(( SELECT discovery_categories.name_ar
           FROM merchants.discovery_categories
          WHERE (discovery_categories.id = d.category_id)), ''::text) AS activity,
    d.stage,
    d.revision,
    d.category_id,
    d.draft_latitude, d.draft_longitude, d.publish_location
   FROM (((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = s.id) AND (g.person_id = m.person_id) AND (g.revoked_at IS NULL))));

-- Retire the old entry points after the location-aware replacements exist.
-- +goose StatementBegin
DO $$ BEGIN
 EXECUTE 'REVOKE ALL ON FUNCTION merchants.review_submission(uuid,bigint,bigint,text,text) FROM scope_runtime';
 EXECUTE 'REVOKE ALL ON FUNCTION merchants.save_categorized_draft(uuid,bigint,bigint,text,text,text,bigint,text) FROM scope_runtime';
END $$;
-- +goose StatementEnd
