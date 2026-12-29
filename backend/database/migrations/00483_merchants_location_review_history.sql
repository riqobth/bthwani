-- +goose Up
ALTER TABLE merchants.store_discovery_locations ADD COLUMN previously_published boolean NOT NULL DEFAULT false;
-- Existing records may have been withdrawn. Require review for their next publication.
UPDATE merchants.store_discovery_locations SET previously_published=true;

CREATE TABLE merchants.store_discovery_location_reviews (
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 before_revision bigint NOT NULL CHECK(before_revision>0),
 after_revision bigint NOT NULL CHECK(after_revision=before_revision+1),
 profile_revision bigint NOT NULL CHECK(profile_revision>0),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 decision text NOT NULL CHECK(decision IN ('approved','rejected')),
 reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 500 AND reason=btrim(reason) AND reason !~ '[[:cntrl:]]'),
 reviewed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(store_id,before_revision)
);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.clear_store_discovery_location() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.revision,NEW.stage,NEW.city,NEW.address) IS DISTINCT FROM (OLD.revision,OLD.stage,OLD.city,OLD.address) THEN
  UPDATE merchants.store_discovery_locations SET
   latitude=CASE WHEN (NEW.stage,NEW.city,NEW.address) IS NOT DISTINCT FROM (OLD.stage,OLD.city,OLD.address)
    AND NEW.stage='published' THEN latitude END,
   longitude=CASE WHEN (NEW.stage,NEW.city,NEW.address) IS NOT DISTINCT FROM (OLD.stage,OLD.city,OLD.address)
    AND NEW.stage='published' THEN longitude END,
   pending_latitude=NULL,pending_longitude=NULL,pending_requested_at=NULL,pending_requested_by=NULL,
   profile_revision=NEW.revision,revision=revision+1
  WHERE store_id=NEW.store_id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.clear_store_discovery_location() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.set_store_discovery_location(subject uuid,target bigint,expected bigint,profile bigint,lat double precision,lon double precision) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE current_profile bigint; prior merchants.store_discovery_locations%ROWTYPE; current_revision bigint; actor_person bigint;
BEGIN
 IF expected IS NULL OR expected<0 OR profile IS NULL OR profile<1 OR
  NOT ((lat IS NULL AND lon IS NULL) OR
   (lat IS NOT NULL AND lon IS NOT NULL AND lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))
 THEN RETURN -3; END IF;
 SELECT m.person_id INTO actor_person FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target AND l.provider_subject=subject
 FOR UPDATE OF o FOR SHARE OF m,l,g;
 IF NOT FOUND THEN RETURN -2; END IF;
 SELECT revision INTO current_profile FROM merchants.store_drafts WHERE store_id=target AND stage='published' FOR SHARE;
 IF NOT FOUND THEN RETURN -2; END IF;
 IF current_profile<>profile THEN RETURN -1; END IF;
 SELECT * INTO prior FROM merchants.store_discovery_locations WHERE store_id=target FOR UPDATE;
 current_revision:=coalesce(prior.revision,0);
 IF current_revision<>expected THEN
  IF current_revision-1=expected AND prior.profile_revision=profile AND
   (((prior.latitude,prior.longitude) IS NOT DISTINCT FROM (lat,lon) AND prior.pending_latitude IS NULL)
    OR (lat IS NOT NULL AND (prior.pending_latitude,prior.pending_longitude) IS NOT DISTINCT FROM (lat,lon)))
  THEN RETURN current_revision; END IF;
  RETURN -1;
 END IF;
 IF current_revision=9223372036854775807 THEN RETURN -1; END IF;
 IF (prior.latitude,prior.longitude) IS NOT DISTINCT FROM (lat,lon) THEN
  IF prior.pending_latitude IS NULL THEN RETURN current_revision; END IF;
  UPDATE merchants.store_discovery_locations SET pending_latitude=NULL,pending_longitude=NULL,
   pending_requested_at=NULL,pending_requested_by=NULL,revision=current_revision+1 WHERE store_id=target;
  RETURN current_revision+1;
 END IF;
 IF lat IS NULL THEN
  UPDATE merchants.store_discovery_locations SET latitude=NULL,longitude=NULL,pending_latitude=NULL,pending_longitude=NULL,
   pending_requested_at=NULL,pending_requested_by=NULL,revision=current_revision+1 WHERE store_id=target;
 ELSIF coalesce(prior.previously_published,false) THEN
  IF (prior.pending_latitude,prior.pending_longitude) IS NOT DISTINCT FROM (lat,lon) THEN RETURN current_revision; END IF;
  UPDATE merchants.store_discovery_locations SET pending_latitude=lat,pending_longitude=lon,
   pending_requested_at=clock_timestamp(),pending_requested_by=actor_person,profile_revision=profile,
   revision=current_revision+1 WHERE store_id=target;
 ELSE
  INSERT INTO merchants.store_discovery_locations(store_id,profile_revision,revision,latitude,longitude,previously_published)
   VALUES(target,profile,current_revision+1,lat,lon,true)
  ON CONFLICT(store_id) DO UPDATE SET profile_revision=excluded.profile_revision,revision=excluded.revision,
   latitude=excluded.latitude,longitude=excluded.longitude,previously_published=true;
 END IF;
 RETURN current_revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid,target bigint,expected bigint,profile bigint,lat double precision,lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid,target bigint,expected bigint,profile bigint,lat double precision,lon double precision) TO scope_runtime;

DROP FUNCTION merchants.review_store_discovery_location(uuid,bigint,bigint,boolean);
-- +goose StatementBegin
CREATE FUNCTION merchants.review_store_discovery_location(operator_subject uuid,target bigint,expected bigint,approve boolean,reason text) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; prior merchants.store_discovery_locations%ROWTYPE; profile bigint;
 review merchants.store_discovery_location_reviews%ROWTYPE;
BEGIN
 IF expected IS NULL OR expected<1 OR expected=9223372036854775807 OR approve IS NULL OR reason IS NULL OR
  char_length(reason) NOT BETWEEN 1 AND 500 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]' THEN RETURN -3; END IF;
 SELECT l.person_id INTO actor FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=operator_subject FOR SHARE OF o,l;
 IF NOT FOUND THEN RETURN -2; END IF;
 SELECT revision INTO profile FROM merchants.store_drafts WHERE store_id=target AND stage='published' FOR SHARE;
 IF NOT FOUND THEN RETURN -2; END IF;
 SELECT * INTO prior FROM merchants.store_discovery_locations WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN -2; END IF;
 SELECT * INTO review FROM merchants.store_discovery_location_reviews WHERE store_id=target AND before_revision=expected;
 IF FOUND THEN
  IF review.actor_id=actor AND review.reason=reason AND review.decision=(CASE WHEN approve THEN 'approved' ELSE 'rejected' END)
   THEN RETURN review.after_revision; END IF;
  RETURN -1;
 END IF;
 IF prior.revision<>expected OR prior.profile_revision<>profile OR prior.pending_latitude IS NULL OR prior.pending_longitude IS NULL
 THEN RETURN -1; END IF;
 INSERT INTO merchants.store_discovery_location_reviews(store_id,before_revision,after_revision,profile_revision,actor_id,decision,reason)
 VALUES(target,expected,expected+1,profile,actor,CASE WHEN approve THEN 'approved' ELSE 'rejected' END,reason);
 UPDATE merchants.store_discovery_locations SET
  latitude=CASE WHEN approve THEN pending_latitude ELSE latitude END,
  longitude=CASE WHEN approve THEN pending_longitude ELSE longitude END,
  previously_published=previously_published OR approve,
  pending_latitude=NULL,pending_longitude=NULL,pending_requested_at=NULL,pending_requested_by=NULL,
  reviewed_at=clock_timestamp(),reviewed_by=actor,revision=expected+1 WHERE store_id=target;
 RETURN expected+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.review_store_discovery_location(operator_subject uuid,target bigint,expected bigint,approve boolean,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.review_store_discovery_location(operator_subject uuid,target bigint,expected bigint,approve boolean,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.operator_store_location_reviews(subject uuid,target bigint,cursor_revision bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
 SELECT coalesce((SELECT jsonb_agg(jsonb_build_object('storeId',r.store_id,'beforeRevision',r.before_revision::text,
  'afterRevision',r.after_revision::text,'profileRevision',r.profile_revision::text,'actorId',r.actor_id,
  'decision',r.decision,'reason',r.reason,'reviewedAt',r.reviewed_at) ORDER BY r.before_revision DESC)
  FROM (SELECT * FROM merchants.store_discovery_location_reviews WHERE store_id=target AND (cursor_revision IS NULL OR before_revision<cursor_revision)
   ORDER BY store_discovery_location_reviews.before_revision DESC LIMIT 100) r),'[]'::jsonb)
 WHERE EXISTS(SELECT FROM identity.identity_links l JOIN operators.operators o
  ON o.person_id=l.person_id AND o.state='active' WHERE l.provider_subject=subject);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.operator_store_location_reviews(subject uuid,target bigint,cursor_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.operator_store_location_reviews(subject uuid,target bigint,cursor_revision bigint) TO scope_runtime;
