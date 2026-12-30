-- +goose Up
CREATE TABLE mobility.ride_tracking_tokens (
 token_hash text PRIMARY KEY CHECK(token_hash ~ '^[0-9a-f]{64}$'),
 ride_id bigint NOT NULL REFERENCES mobility.rides(id),
 version bigint NOT NULL CHECK(version BETWEEN 1 AND 9007199254740991),
 UNIQUE(ride_id,version)
);
CREATE TABLE mobility.ride_tracking_links (
 ride_id bigint PRIMARY KEY REFERENCES mobility.rides(id),
 version bigint NOT NULL CHECK(version BETWEEN 1 AND 9007199254740991),
 token_hash text NOT NULL UNIQUE REFERENCES mobility.ride_tracking_tokens(token_hash),
 expires_at timestamptz NOT NULL CHECK(isfinite(expires_at)),
 revoked_at timestamptz,
 created_by bigint NOT NULL REFERENCES identity.people(id),
 ride_revision bigint NOT NULL,
 pickup_address text NOT NULL,
 dropoff_address text NOT NULL
);

-- +goose StatementBegin
CREATE FUNCTION mobility.ride_tracking_state(l mobility.ride_tracking_links,r mobility.rides) RETURNS jsonb
 LANGUAGE sql VOLATILE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('version',coalesce(l.version,0),'expiresAt',l.expires_at,
 'active',coalesce(l.revoked_at IS NULL AND l.expires_at>clock_timestamp()
  AND r.status IN ('assigned','arrived','in_progress') AND r.captain_person_id IS NOT NULL
  AND l.pickup_address=r.pickup_address AND l.dropoff_address=r.dropoff_address,false));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.ride_tracking_state(l mobility.ride_tracking_links,r mobility.rides) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION mobility.invalidate_ride_tracking() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.pickup_address,NEW.dropoff_address,NEW.customer_person_id)
  IS DISTINCT FROM (OLD.pickup_address,OLD.dropoff_address,OLD.customer_person_id)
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
CREATE FUNCTION mobility.read_ride_tracking(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r mobility.rides%ROWTYPE; l mobility.ride_tracking_links%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO r FROM mobility.rides WHERE id=target AND customer_person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO l FROM mobility.ride_tracking_links WHERE ride_id=target FOR SHARE;
 RETURN mobility.ride_tracking_state(l,r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.read_ride_tracking(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.read_ride_tracking(subject uuid,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.change_ride_tracking(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r mobility.rides%ROWTYPE; l mobility.ride_tracking_links%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 SELECT * INTO r FROM mobility.rides WHERE id=target AND customer_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected NOT BETWEEN 0 AND 9007199254740990 OR
  (hash IS NOT NULL AND (hash !~ '^[0-9a-f]{64}$' OR reviewed_revision IS NULL OR
   reviewed_revision NOT BETWEEN 1 AND 9007199254740991 OR pickup IS NULL OR dropoff IS NULL)) OR
  (hash IS NULL AND (reviewed_revision IS NOT NULL OR pickup IS NOT NULL OR dropoff IS NOT NULL))
 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO l FROM mobility.ride_tracking_links WHERE ride_id=target FOR UPDATE;
 IF FOUND AND l.version=expected+1 AND l.created_by=actor AND
  ((hash IS NOT NULL AND l.token_hash=hash AND l.revoked_at IS NULL AND l.expires_at>clock_timestamp()
    AND l.ride_revision=reviewed_revision AND l.pickup_address=pickup AND l.dropoff_address=dropoff)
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
   r.revision<>reviewed_revision OR r.pickup_address<>pickup OR r.dropoff_address<>dropoff
  THEN RETURN '409'::jsonb; END IF;
  INSERT INTO mobility.ride_tracking_tokens(token_hash,ride_id,version) VALUES(hash,target,expected+1)
   ON CONFLICT(token_hash) DO NOTHING;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  INSERT INTO mobility.ride_tracking_links(ride_id,version,token_hash,expires_at,created_by,ride_revision,pickup_address,dropoff_address)
   VALUES(target,expected+1,hash,clock_timestamp()+interval '1 hour',actor,reviewed_revision,pickup,dropoff)
  ON CONFLICT(ride_id) DO UPDATE SET version=excluded.version,token_hash=excluded.token_hash,
   expires_at=excluded.expires_at,created_by=excluded.created_by,ride_revision=excluded.ride_revision,
   pickup_address=excluded.pickup_address,dropoff_address=excluded.dropoff_address,revoked_at=NULL RETURNING * INTO l;
 END IF;
 RETURN mobility.ride_tracking_state(l,r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.change_ride_tracking(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.change_ride_tracking(subject uuid,target bigint,expected bigint,hash text,reviewed_revision bigint,pickup text,dropoff text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.public_ride_tracking(hash text) RETURNS jsonb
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
  l.pickup_address<>r.pickup_address OR l.dropoff_address<>r.dropoff_address THEN RETURN '404'::jsonb; END IF;
 RETURN jsonb_build_object('status',r.status,'pickupAddress',l.pickup_address,
  'dropoffAddress',l.dropoff_address,'expiresAt',l.expires_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.public_ride_tracking(hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.public_ride_tracking(hash text) TO scope_runtime;
