-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION merchants.clear_store_discovery_location() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION merchants.clear_store_discovery_location() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_marketplace_consent(subject uuid, target bigint, expected bigint, allowed boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION merchants.set_marketplace_consent(subject uuid, target bigint, expected bigint, allowed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_marketplace_consent(subject uuid, target bigint, expected bigint, allowed boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_discovery_location(subject uuid, target bigint, expected bigint, profile bigint, lat double precision, lon double precision) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_search_indexing(subject uuid, target bigint, expected bigint, enabled boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION merchants.set_store_search_indexing(subject uuid, target bigint, expected bigint, enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_search_indexing(subject uuid, target bigint, expected bigint, enabled boolean) TO scope_runtime;
