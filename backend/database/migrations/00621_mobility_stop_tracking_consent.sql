-- +goose Up
ALTER TABLE mobility.ride_tracking_links ADD COLUMN intermediate_address text;
ALTER TABLE mobility.ride_tracking_links ADD CONSTRAINT ride_tracking_intermediate_address_check CHECK(intermediate_address IS NULL OR (char_length(intermediate_address) BETWEEN 1 AND 240 AND intermediate_address=btrim(intermediate_address) AND intermediate_address !~ '[[:cntrl:]]'));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.ride_tracking_state(l mobility.ride_tracking_links,r mobility.rides) RETURNS jsonb
 LANGUAGE sql VOLATILE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('version',coalesce(l.version,0),'expiresAt',l.expires_at,
 'active',coalesce(l.revoked_at IS NULL AND l.expires_at>clock_timestamp()
  AND r.status IN ('assigned','arrived','in_progress') AND r.captain_person_id IS NOT NULL
  AND l.pickup_address=r.pickup_address AND l.dropoff_address=r.dropoff_address AND l.intermediate_address IS NOT DISTINCT FROM r.intermediate_address,false));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.ride_tracking_state(l mobility.ride_tracking_links,r mobility.rides) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.invalidate_ride_tracking() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.pickup_area_id,NEW.pickup_address,NEW.pickup_access_note,NEW.pickup_latitude,NEW.pickup_longitude,NEW.intermediate_area_id,NEW.intermediate_address,NEW.intermediate_access_note,NEW.intermediate_latitude,NEW.intermediate_longitude,NEW.dropoff_area_id,NEW.dropoff_address,NEW.dropoff_access_note,NEW.dropoff_latitude,NEW.dropoff_longitude,NEW.customer_person_id,NEW.captain_person_id)
  IS DISTINCT FROM (OLD.pickup_area_id,OLD.pickup_address,OLD.pickup_access_note,OLD.pickup_latitude,OLD.pickup_longitude,OLD.intermediate_area_id,OLD.intermediate_address,OLD.intermediate_access_note,OLD.intermediate_latitude,OLD.intermediate_longitude,OLD.dropoff_area_id,OLD.dropoff_address,OLD.dropoff_access_note,OLD.dropoff_latitude,OLD.dropoff_longitude,OLD.customer_person_id,OLD.captain_person_id)
  OR NEW.status NOT IN ('assigned','arrived','in_progress') OR NEW.captain_person_id IS NULL THEN
  UPDATE mobility.ride_tracking_links SET version=version+1,revoked_at=clock_timestamp()
   WHERE ride_id=NEW.id AND revoked_at IS NULL;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.invalidate_ride_tracking() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.public_ride_tracking(hash text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target bigint; r mobility.rides%ROWTYPE; l mobility.ride_tracking_links%ROWTYPE;
BEGIN
 IF hash IS NULL OR hash !~ '^[0-9a-f]{64}$' THEN RETURN '404'::jsonb; END IF;
 SELECT ride_id INTO target FROM mobility.ride_tracking_tokens WHERE token_hash=hash;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO r FROM mobility.rides WHERE id=target FOR SHARE;
 SELECT * INTO l FROM mobility.ride_tracking_links WHERE ride_id=target FOR SHARE;
 IF NOT FOUND OR l.token_hash<>hash OR l.revoked_at IS NOT NULL OR l.expires_at<=clock_timestamp() OR
  r.status NOT IN ('assigned','arrived','in_progress') OR r.captain_person_id IS NULL OR
  l.pickup_address<>r.pickup_address OR l.dropoff_address<>r.dropoff_address OR l.intermediate_address IS DISTINCT FROM r.intermediate_address THEN RETURN '404'::jsonb; END IF;
 RETURN jsonb_build_object('status',r.status,'pickupAddress',l.pickup_address,
  'dropoffAddress',l.dropoff_address,'intermediateAddress',l.intermediate_address,'expiresAt',l.expires_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.public_ride_tracking(hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.public_ride_tracking(hash text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.change_ride_tracking_route(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text,intermediate text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r mobility.rides%ROWTYPE; l mobility.ride_tracking_links%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO r FROM mobility.rides WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected NOT BETWEEN 0 AND 9007199254740990 OR
  (hash IS NOT NULL AND (hash !~ '^[0-9a-f]{64}$' OR reviewed_revision IS NULL OR
   reviewed_revision NOT BETWEEN 1 AND 9007199254740991 OR pickup IS NULL OR dropoff IS NULL OR (intermediate IS NOT NULL AND (char_length(intermediate) NOT BETWEEN 1 AND 240 OR intermediate<>btrim(intermediate) OR intermediate ~ '[[:cntrl:]]')))) OR
  (hash IS NULL AND (reviewed_revision IS NOT NULL OR pickup IS NOT NULL OR dropoff IS NOT NULL OR intermediate IS NOT NULL))
 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO l FROM mobility.ride_tracking_links WHERE ride_id=target FOR UPDATE;
 IF FOUND AND l.version=expected+1 AND l.created_by=actor AND
  ((hash IS NOT NULL AND l.token_hash=hash AND l.revoked_at IS NULL AND l.expires_at>clock_timestamp()
    AND l.ride_revision=reviewed_revision AND l.pickup_address=pickup AND l.dropoff_address=dropoff AND l.intermediate_address IS NOT DISTINCT FROM intermediate)
   OR (hash IS NULL AND l.revoked_at IS NOT NULL)) THEN
  RETURN mobility.ride_tracking_state(l,r);
 END IF;
 IF coalesce(l.version,0)<>expected THEN RETURN '409'::jsonb; END IF;
 IF hash IS NULL THEN
  IF l.version IS NULL THEN RETURN '409'::jsonb; END IF;
  UPDATE mobility.ride_tracking_links SET version=version+1,revoked_at=clock_timestamp(),created_by=actor
   WHERE ride_id=target RETURNING * INTO l;
 ELSE
  IF r.status NOT IN ('assigned','arrived','in_progress') OR r.captain_person_id IS NULL OR
   r.revision<>reviewed_revision OR r.pickup_address<>pickup OR r.dropoff_address<>dropoff OR r.intermediate_address IS DISTINCT FROM intermediate
  THEN RETURN '409'::jsonb; END IF;
  INSERT INTO mobility.ride_tracking_tokens(token_hash,ride_id,version) VALUES(hash,target,expected+1)
   ON CONFLICT(token_hash) DO NOTHING;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  INSERT INTO mobility.ride_tracking_links(ride_id,version,token_hash,expires_at,created_by,ride_revision,pickup_address,dropoff_address,intermediate_address)
   VALUES(target,expected+1,hash,clock_timestamp()+interval '1 hour',actor,reviewed_revision,pickup,dropoff,intermediate)
  ON CONFLICT(ride_id) DO UPDATE SET version=excluded.version,token_hash=excluded.token_hash,
   expires_at=excluded.expires_at,created_by=excluded.created_by,ride_revision=excluded.ride_revision,
   pickup_address=excluded.pickup_address,dropoff_address=excluded.dropoff_address,intermediate_address=excluded.intermediate_address,revoked_at=NULL RETURNING * INTO l;
 END IF;
 RETURN mobility.ride_tracking_state(l,r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.change_ride_tracking_route(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text,intermediate text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.change_ride_tracking_route(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text,intermediate text) TO scope_runtime;

-- Existing two-point consent callers cannot authorize a ride with an undisclosed stop.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.change_ride_tracking(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT mobility.change_ride_tracking_route(subject,target,expected,hash,reviewed_revision,pickup,dropoff,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.change_ride_tracking(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.change_ride_tracking(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text) TO scope_runtime;
