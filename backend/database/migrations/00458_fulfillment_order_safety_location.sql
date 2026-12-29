-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.start_live_location(subject uuid, target bigint, session_key uuid) RETURNS integer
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
    IF commerce.order_safety_active(target) THEN RETURN 409; END IF;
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
CREATE OR REPLACE FUNCTION fulfillment.write_live_location(subject uuid, target bigint, session_key uuid, lat double precision, lon double precision) RETURNS integer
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
    IF commerce.order_safety_active(target) THEN RETURN 409; END IF;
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.read_live_location(subject uuid, target bigint) RETURNS TABLE(latitude double precision, longitude double precision, updated_at timestamptz)
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 PERFORM 1 FROM commerce.orders o JOIN identity.identity_links i ON i.person_id=o.customer_person_id
 WHERE o.id=target AND o.status='ready' AND i.provider_subject=subject FOR SHARE OF o;
 IF NOT FOUND OR commerce.order_safety_active(target) THEN RETURN; END IF;
 RETURN QUERY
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
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.read_live_location(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.read_live_location(subject uuid, target bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.stop_order_location(target bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 PERFORM 1 FROM commerce.orders WHERE id=target FOR UPDATE;
 PERFORM fulfillment.revoke_location_session(s.order_id,s.captain_id,s.session_id)
 FROM fulfillment.location_sessions s WHERE s.order_id=target;
 DELETE FROM fulfillment.live_locations WHERE order_id=target;
 DELETE FROM fulfillment.location_sessions WHERE order_id=target;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.stop_order_location(target bigint) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.stop_order_location_on_hold() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.action='hold' THEN PERFORM fulfillment.stop_order_location(NEW.order_id); END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.stop_order_location_on_hold() FROM PUBLIC;
-- +goose StatementBegin
DO $$
DECLARE o bigint;
BEGIN
 FOR o IN SELECT DISTINCT order_id FROM fulfillment.location_sessions
  UNION SELECT DISTINCT order_id FROM fulfillment.live_locations
 LOOP
  IF commerce.order_safety_active(o) THEN PERFORM fulfillment.stop_order_location(o); END IF;
 END LOOP;
END;
$$;
-- +goose StatementEnd
