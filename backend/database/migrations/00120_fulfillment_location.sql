-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.capture_pickup_location() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO fulfillment.pickup_locations(order_id,store_name,city,address)
    SELECT NEW.order_id,s.name,s.city,s.address
    FROM commerce.orders o JOIN merchants.published_stores s ON s.id=o.store_id
    WHERE o.id=NEW.order_id AND char_length(s.name) BETWEEN 1 AND 100
      AND char_length(s.city) BETWEEN 1 AND 100 AND char_length(s.address) BETWEEN 1 AND 240
      AND s.name=btrim(s.name) AND s.city=btrim(s.city) AND s.address=btrim(s.address)
      AND s.name !~ '[[:cntrl:]]' AND s.city !~ '[[:cntrl:]]' AND s.address !~ '[[:cntrl:]]';
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.capture_pickup_location() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.clear_finished_location() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NEW.stage NOT IN ('authorized','picked_up') OR NEW.captain_id IS DISTINCT FROM OLD.captain_id THEN
      DELETE FROM fulfillment.live_locations WHERE order_id=NEW.order_id;
      DELETE FROM fulfillment.location_sessions WHERE order_id=NEW.order_id;
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.clear_finished_location() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.clear_live_location_session(subject uuid, target bigint, session_key uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; task fulfillment.deliveries%ROWTYPE;
BEGIN
    IF session_key IS NULL OR session_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN 400; END IF;
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
    IF NOT FOUND THEN RETURN 200; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target;
    IF task.captain_id IS DISTINCT FROM person OR task.stage NOT IN ('authorized','picked_up') THEN RETURN 200; END IF;
    PERFORM fulfillment.revoke_location_session(target,person,session_key);
    DELETE FROM fulfillment.live_locations l USING fulfillment.location_sessions s
      WHERE l.order_id=target AND s.order_id=l.order_id AND l.captain_id=person
        AND s.captain_id=person AND s.session_id=session_key;
    DELETE FROM fulfillment.location_sessions
      WHERE order_id=target AND captain_id=person AND session_id=session_key;
    RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.clear_live_location_session(subject uuid, target bigint, session_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.clear_live_location_session(subject uuid, target bigint, session_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.fence_suspended_location() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF OLD.active AND NOT NEW.active THEN
        NEW.location_revoked_at:=clock_timestamp();
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.fence_suspended_location() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.read_live_location(subject uuid, target bigint) RETURNS TABLE(latitude double precision, longitude double precision, updated_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT l.latitude,l.longitude,l.updated_at
    FROM fulfillment.live_locations l
    JOIN fulfillment.location_sessions s ON s.order_id=l.order_id AND s.captain_id=l.captain_id
    JOIN fulfillment.captains c ON c.person_id=l.captain_id AND c.active
    JOIN fulfillment.deliveries d ON d.order_id=l.order_id AND d.captain_id=l.captain_id
    JOIN commerce.orders o ON o.id=d.order_id AND o.status='ready'
    JOIN identity.identity_links i ON i.person_id=o.customer_person_id AND i.provider_subject=subject
    WHERE l.order_id=target AND d.stage IN ('authorized','picked_up')
      AND (c.location_revoked_at IS NULL OR s.started_at>c.location_revoked_at)
      AND s.started_at>statement_timestamp()-interval '12 hours'
      AND l.updated_at>statement_timestamp()-interval '90 seconds';
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.read_live_location(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.read_live_location(subject uuid, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.revoke_location_session(target bigint, person bigint, session_key uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF EXISTS(SELECT FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person
      AND session_id='00000000-0000-0000-0000-000000000000') THEN RETURN; END IF;
    -- Callers hold the order lock. At the limit, fence all future starts
    -- for this Captain and delivery while preserving other active sessions.
    IF (SELECT count(*) FROM fulfillment.location_session_revocations
        WHERE order_id=target AND captain_id=person)>=128 THEN
      INSERT INTO fulfillment.location_session_revocations(order_id,captain_id,session_id)
        VALUES(target,person,'00000000-0000-0000-0000-000000000000') ON CONFLICT DO NOTHING;
    ELSE
      INSERT INTO fulfillment.location_session_revocations(order_id,captain_id,session_id)
        VALUES(target,person,session_key) ON CONFLICT DO NOTHING;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.revoke_location_session(target bigint, person bigint, session_key uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.start_live_location(subject uuid, target bigint, session_key uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
    IF EXISTS(SELECT FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person AND session_id=session_key) THEN RETURN 409; END IF;
    IF EXISTS(SELECT FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person AND session_id=session_key) THEN
      IF EXISTS(SELECT FROM fulfillment.location_sessions s JOIN fulfillment.captains c ON c.person_id=s.captain_id
        WHERE s.order_id=target AND s.session_id=session_key AND c.location_revoked_at IS NOT NULL
          AND s.started_at<=c.location_revoked_at) THEN RETURN 409; END IF;
      RETURN 200;
    END IF;
    -- A displaced session cannot replace its successor through a delayed start.
    IF EXISTS(SELECT FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person
      AND session_id='00000000-0000-0000-0000-000000000000') THEN RETURN 409; END IF;
    IF (SELECT count(*) FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person)>=128 THEN
      RETURN 409;
    END IF;
    PERFORM fulfillment.revoke_location_session(order_id,captain_id,session_id)
      FROM fulfillment.location_sessions WHERE order_id=target AND session_id<>session_key;
    DELETE FROM fulfillment.live_locations WHERE order_id=target;
    INSERT INTO fulfillment.location_sessions(order_id,captain_id,session_id) VALUES(target,person,session_key)
      ON CONFLICT(order_id) DO UPDATE SET captain_id=excluded.captain_id,session_id=excluded.session_id,started_at=clock_timestamp();
    RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.start_live_location(subject uuid, target bigint, session_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.start_live_location(subject uuid, target bigint, session_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.write_live_location(subject uuid, target bigint, session_key uuid, lat double precision, lon double precision) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
    IF NOT EXISTS(SELECT FROM fulfillment.location_sessions s JOIN fulfillment.captains c ON c.person_id=s.captain_id
      WHERE s.order_id=target AND s.captain_id=person AND s.session_id=session_key
        AND s.started_at>clock_timestamp()-interval '12 hours'
        AND (c.location_revoked_at IS NULL OR s.started_at>c.location_revoked_at)) THEN RETURN 404; END IF;
    INSERT INTO fulfillment.live_locations(order_id,captain_id,latitude,longitude)
      VALUES(target,person,lat,lon)
      ON CONFLICT(order_id) DO UPDATE SET captain_id=excluded.captain_id,latitude=excluded.latitude,
        longitude=excluded.longitude,updated_at=clock_timestamp()
      WHERE fulfillment.live_locations.updated_at <= clock_timestamp()-interval '5 seconds';
    RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.write_live_location(subject uuid, target bigint, session_key uuid, lat double precision, lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.write_live_location(subject uuid, target bigint, session_key uuid, lat double precision, lon double precision) TO scope_runtime;
