-- +goose Up
CREATE TABLE fulfillment.location_sessions (
    order_id bigint PRIMARY KEY REFERENCES fulfillment.deliveries(order_id),
    captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    session_id uuid NOT NULL,
    started_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON fulfillment.location_sessions FROM PUBLIC,scope_runtime;
CREATE TABLE fulfillment.live_locations (
    order_id bigint PRIMARY KEY REFERENCES fulfillment.deliveries(order_id),
    captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
    longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON fulfillment.live_locations FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.start_live_location(subject uuid,target bigint,session_key uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; task fulfillment.deliveries%ROWTYPE;
BEGIN
    IF session_key IS NULL OR session_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN 400; END IF;
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
    IF NOT FOUND THEN RETURN 404; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target;
    IF task.captain_id IS DISTINCT FROM person OR task.stage NOT IN ('authorized','picked_up') THEN RETURN 404; END IF;
    PERFORM 1 FROM fulfillment.captains WHERE person_id=person AND active FOR SHARE;
    IF NOT FOUND THEN RETURN 404; END IF;
    IF EXISTS(SELECT FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person AND session_id=session_key)
      THEN RETURN 200; END IF;
    DELETE FROM fulfillment.live_locations WHERE order_id=target;
    INSERT INTO fulfillment.location_sessions(order_id,captain_id,session_id) VALUES(target,person,session_key)
      ON CONFLICT(order_id) DO UPDATE SET captain_id=excluded.captain_id,session_id=excluded.session_id,started_at=clock_timestamp();
    RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.write_live_location(subject uuid, target bigint, session_key uuid, lat double precision, lon double precision)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; task fulfillment.deliveries%ROWTYPE;
BEGIN
    IF lat IS NULL OR lon IS NULL OR NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180) THEN RETURN 400; END IF;
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    -- Use the same order lock as delivery transitions.
    PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
    IF NOT FOUND THEN RETURN 404; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target;
    IF task.captain_id IS DISTINCT FROM person OR task.stage NOT IN ('authorized','picked_up') THEN RETURN 404; END IF;
    PERFORM 1 FROM fulfillment.captains WHERE person_id=person AND active FOR SHARE;
    IF NOT FOUND THEN RETURN 404; END IF;
    IF NOT EXISTS(SELECT FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person
      AND session_id=session_key AND started_at>clock_timestamp()-interval '12 hours') THEN RETURN 404; END IF;
    INSERT INTO fulfillment.live_locations(order_id,captain_id,latitude,longitude)
      VALUES(target,person,lat,lon)
      ON CONFLICT(order_id) DO UPDATE SET captain_id=excluded.captain_id,latitude=excluded.latitude,
        longitude=excluded.longitude,updated_at=clock_timestamp()
      WHERE fulfillment.live_locations.updated_at <= clock_timestamp()-interval '5 seconds';
    RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.read_live_location(subject uuid,target bigint)
RETURNS TABLE(latitude double precision,longitude double precision,updated_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT l.latitude,l.longitude,l.updated_at FROM fulfillment.live_locations l
    JOIN fulfillment.deliveries d ON d.order_id=l.order_id AND d.captain_id=l.captain_id
    JOIN commerce.orders o ON o.id=d.order_id AND o.status='ready'
    JOIN identity.identity_links i ON i.person_id=o.customer_person_id AND i.provider_subject=subject
    WHERE l.order_id=target AND d.stage IN ('authorized','picked_up')
      AND l.updated_at > statement_timestamp()-interval '90 seconds';
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.clear_live_location(subject uuid,target bigint)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint;
BEGIN
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    PERFORM 1 FROM commerce.orders WHERE id=target FOR UPDATE;
    DELETE FROM fulfillment.live_locations WHERE order_id=target AND captain_id=person;
    DELETE FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person;
    RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.clear_finished_location() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    IF NEW.stage NOT IN ('authorized','picked_up') OR NEW.captain_id IS DISTINCT FROM OLD.captain_id THEN
      DELETE FROM fulfillment.live_locations WHERE order_id=NEW.order_id;
      DELETE FROM fulfillment.location_sessions WHERE order_id=NEW.order_id;
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER clear_finished_location AFTER UPDATE OF stage,captain_id ON fulfillment.deliveries
FOR EACH ROW EXECUTE FUNCTION fulfillment.clear_finished_location();
REVOKE ALL ON FUNCTION fulfillment.start_live_location(uuid,bigint,uuid),fulfillment.write_live_location(uuid,bigint,uuid,double precision,double precision),
 fulfillment.read_live_location(uuid,bigint),fulfillment.clear_live_location(uuid,bigint),
 fulfillment.clear_finished_location() FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION fulfillment.start_live_location(uuid,bigint,uuid),fulfillment.write_live_location(uuid,bigint,uuid,double precision,double precision),
 fulfillment.read_live_location(uuid,bigint),fulfillment.clear_live_location(uuid,bigint) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves active delivery obligations.
