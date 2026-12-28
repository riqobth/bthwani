-- +goose Up
SET LOCAL check_function_bodies = off;

ALTER TABLE merchants.store_discovery_locations
  ADD COLUMN pending_latitude double precision,
  ADD COLUMN pending_longitude double precision,
  ADD COLUMN pending_requested_at timestamp with time zone,
  ADD COLUMN pending_requested_by bigint,
  ADD COLUMN reviewed_at timestamp with time zone,
  ADD COLUMN reviewed_by bigint,
  ADD CONSTRAINT store_discovery_locations_pending_check CHECK (
    (pending_latitude IS NULL AND pending_longitude IS NULL)
    OR (
      pending_latitude IS NOT NULL
      AND pending_longitude IS NOT NULL
      AND pending_latitude BETWEEN -90 AND 90
      AND pending_longitude BETWEEN -180 AND 180
    )
  );

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
 SELECT revision INTO current_profile FROM merchants.store_drafts
 WHERE store_id=target AND stage='published' FOR SHARE;
 IF NOT FOUND THEN RETURN -2; END IF;
 IF current_profile<>profile THEN RETURN -1; END IF;
 SELECT * INTO prior FROM merchants.store_discovery_locations WHERE store_id=target FOR UPDATE;
 current_revision:=coalesce(prior.revision,0);
 IF current_revision<>expected THEN
  IF current_revision-1=expected AND prior.profile_revision=profile AND
   ((prior.latitude,prior.longitude) IS NOT DISTINCT FROM (lat,lon)
    OR (prior.pending_latitude,prior.pending_longitude) IS NOT DISTINCT FROM (lat,lon))
  THEN RETURN current_revision; END IF;
  RETURN -1;
 END IF;
 IF current_revision=9223372036854775807 THEN RETURN -1; END IF;
 -- Decision #194: updating an already-published Store map location requires Operator approval.
 -- Keep the live published location active until reviewed.
 IF prior.latitude IS NOT NULL AND lat IS NOT NULL AND
  (prior.latitude,prior.longitude) IS DISTINCT FROM (lat,lon) THEN
  IF (prior.pending_latitude,prior.pending_longitude) IS NOT DISTINCT FROM (lat,lon) THEN
   RETURN current_revision;
  END IF;
  UPDATE merchants.store_discovery_locations
  SET profile_revision=profile,revision=current_revision+1,
      pending_latitude=lat,pending_longitude=lon,
      pending_requested_at=pg_catalog.now(),pending_requested_by=actor_person
  WHERE store_id=target;
  RETURN current_revision+1;
 END IF;
 IF (prior.latitude,prior.longitude) IS NOT DISTINCT FROM (lat,lon) AND
  (lat IS NULL OR prior.profile_revision=profile) AND prior.pending_latitude IS NULL THEN
  RETURN current_revision;
 END IF;
 INSERT INTO merchants.store_discovery_locations(store_id,profile_revision,revision,latitude,longitude,pending_latitude,pending_longitude,pending_requested_at,pending_requested_by)
 VALUES(target,profile,current_revision+1,lat,lon,NULL,NULL,NULL,NULL)
 ON CONFLICT(store_id) DO UPDATE SET
  profile_revision=excluded.profile_revision,revision=excluded.revision,
  latitude=excluded.latitude,longitude=excluded.longitude,
  pending_latitude=NULL,pending_longitude=NULL,pending_requested_at=NULL,pending_requested_by=NULL;
 RETURN current_revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.review_store_discovery_location(operator_subject uuid, target bigint, expected bigint, approve boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE op_person bigint; prior merchants.store_discovery_locations%ROWTYPE;
BEGIN
 IF expected IS NULL OR expected<1 OR approve IS NULL THEN RETURN -3; END IF;
 SELECT l.person_id INTO op_person FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=operator_subject
 FOR SHARE OF o,l;
 IF NOT FOUND THEN RETURN -2; END IF;
 SELECT * INTO prior FROM merchants.store_discovery_locations WHERE store_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN -2; END IF;
 IF prior.revision<>expected OR prior.pending_latitude IS NULL OR prior.pending_longitude IS NULL THEN
  RETURN -1;
 END IF;
 IF prior.revision=9223372036854775807 THEN RETURN -1; END IF;
 IF approve THEN
  UPDATE merchants.store_discovery_locations
  SET latitude=pending_latitude,longitude=pending_longitude,
      pending_latitude=NULL,pending_longitude=NULL,
      pending_requested_at=NULL,pending_requested_by=NULL,
      reviewed_at=pg_catalog.now(),reviewed_by=op_person,
      revision=prior.revision+1
  WHERE store_id=target;
 ELSE
  UPDATE merchants.store_discovery_locations
  SET pending_latitude=NULL,pending_longitude=NULL,
      pending_requested_at=NULL,pending_requested_by=NULL,
      reviewed_at=pg_catalog.now(),reviewed_by=op_person,
      revision=prior.revision+1
  WHERE store_id=target;
 END IF;
 RETURN prior.revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.review_store_discovery_location(operator_subject uuid, target bigint, expected bigint, approve boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.review_store_discovery_location(operator_subject uuid, target bigint, expected bigint, approve boolean) TO scope_runtime;

CREATE OR REPLACE VIEW merchants.owner_store_discovery_locations AS
 SELECT l.provider_subject,
    d.store_id,
    d.city,
    d.address,
    d.revision AS profile_revision,
    COALESCE(p.revision, (0)::bigint) AS revision,
    p.latitude,
    p.longitude,
    p.pending_latitude,
    p.pending_longitude,
    p.pending_requested_at
   FROM (((((merchants.store_drafts d
     JOIN merchants.store_owners o ON ((o.store_id = d.store_id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.person_id = m.person_id) AND (g.store_id = d.store_id) AND (g.revoked_at IS NULL))))
     LEFT JOIN merchants.store_discovery_locations p ON (((p.store_id = d.store_id) AND (p.profile_revision = d.revision))))
  WHERE (d.stage = 'published'::text);
GRANT SELECT ON TABLE merchants.owner_store_discovery_locations TO scope_runtime;

-- +goose Down
DROP FUNCTION IF EXISTS merchants.review_store_discovery_location(uuid, bigint, bigint, boolean);
