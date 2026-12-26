-- +goose Up
-- A point is public only after the Store owner explicitly publishes it.
CREATE TABLE merchants.store_discovery_locations (
 store_id bigint PRIMARY KEY REFERENCES merchants.stores(id),
 profile_revision bigint NOT NULL CHECK(profile_revision>0),
 revision bigint NOT NULL CHECK(revision>0),
 latitude double precision,
 longitude double precision,
 CHECK((latitude IS NULL AND longitude IS NULL) OR
  (latitude IS NOT NULL AND longitude IS NOT NULL AND latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180))
);
REVOKE ALL ON merchants.store_discovery_locations FROM PUBLIC,scope_runtime;

CREATE VIEW merchants.owner_store_discovery_locations AS
 SELECT l.provider_subject,d.store_id,d.city,d.address,d.revision AS profile_revision,
  coalesce(p.revision,0)::bigint AS revision,
  p.latitude,p.longitude
 FROM merchants.store_drafts d
 JOIN merchants.store_owners o ON o.store_id=d.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=d.store_id AND g.revoked_at IS NULL
 LEFT JOIN merchants.store_discovery_locations p ON p.store_id=d.store_id AND p.profile_revision=d.revision
 WHERE d.stage='published';
REVOKE ALL ON merchants.owner_store_discovery_locations FROM PUBLIC;
GRANT SELECT ON merchants.owner_store_discovery_locations TO scope_runtime;

CREATE VIEW merchants.public_store_discovery_locations AS
 SELECT s.id,p.latitude,p.longitude FROM merchants.direct_stores s
 JOIN merchants.store_drafts d ON d.store_id=s.id
 JOIN merchants.store_discovery_locations p ON p.store_id=s.id AND p.profile_revision=d.revision
 WHERE p.latitude IS NOT NULL AND p.longitude IS NOT NULL;
REVOKE ALL ON merchants.public_store_discovery_locations FROM PUBLIC;
GRANT SELECT ON merchants.public_store_discovery_locations TO scope_runtime;

-- A changed profile must be reviewed and its point published again.
-- +goose StatementBegin
CREATE FUNCTION merchants.clear_store_discovery_location() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF (NEW.revision,NEW.stage,NEW.city,NEW.address) IS DISTINCT FROM (OLD.revision,OLD.stage,OLD.city,OLD.address) THEN
  UPDATE merchants.store_discovery_locations SET latitude=NULL,longitude=NULL,
   profile_revision=NEW.revision,revision=revision+1
  WHERE store_id=NEW.store_id AND latitude IS NOT NULL;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER clear_store_discovery_location AFTER UPDATE OF revision,stage,city,address ON merchants.store_drafts
FOR EACH ROW EXECUTE FUNCTION merchants.clear_store_discovery_location();
REVOKE ALL ON FUNCTION merchants.clear_store_discovery_location() FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_discovery_location(subject uuid,target bigint,expected bigint,profile bigint,
 lat double precision,lon double precision) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE current_profile bigint; prior merchants.store_discovery_locations%ROWTYPE; current_revision bigint;
BEGIN
 IF expected IS NULL OR expected<0 OR profile IS NULL OR profile<1 OR
  NOT ((lat IS NULL AND lon IS NULL) OR
    (lat IS NOT NULL AND lon IS NOT NULL AND lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))
 THEN RETURN -3; END IF;
 PERFORM 1 FROM merchants.store_owners o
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
   (prior.latitude,prior.longitude) IS NOT DISTINCT FROM (lat,lon) THEN RETURN current_revision; END IF;
  RETURN -1;
 END IF;
 IF (prior.latitude,prior.longitude) IS NOT DISTINCT FROM (lat,lon) AND
  (lat IS NULL OR prior.profile_revision=profile) THEN RETURN current_revision; END IF;
 IF current_revision=9223372036854775807 THEN RETURN -1; END IF;
 INSERT INTO merchants.store_discovery_locations(store_id,profile_revision,revision,latitude,longitude)
 VALUES(target,profile,current_revision+1,lat,lon)
 ON CONFLICT(store_id) DO UPDATE SET profile_revision=excluded.profile_revision,revision=excluded.revision,
  latitude=excluded.latitude,longitude=excluded.longitude;
 RETURN current_revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_discovery_location(uuid,bigint,bigint,bigint,double precision,double precision) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_store_discovery_location(uuid,bigint,bigint,bigint,double precision,double precision) TO scope_runtime;

-- +goose Down
DROP FUNCTION merchants.set_store_discovery_location(uuid,bigint,bigint,bigint,double precision,double precision);
DROP TRIGGER clear_store_discovery_location ON merchants.store_drafts;
DROP FUNCTION merchants.clear_store_discovery_location();
DROP VIEW merchants.public_store_discovery_locations;
DROP VIEW merchants.owner_store_discovery_locations;
DROP TABLE merchants.store_discovery_locations;
