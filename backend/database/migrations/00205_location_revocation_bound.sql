-- +goose Up
-- Compact any existing oversized groups without removing their fence.
INSERT INTO fulfillment.location_session_revocations(order_id,captain_id,session_id)
SELECT order_id,captain_id,'00000000-0000-0000-0000-000000000000'::uuid
FROM fulfillment.location_session_revocations GROUP BY order_id,captain_id HAVING count(*)>=128
ON CONFLICT DO NOTHING;
DELETE FROM fulfillment.location_session_revocations r USING fulfillment.location_session_revocations fence
WHERE r.order_id=fence.order_id AND r.captain_id=fence.captain_id
  AND fence.session_id='00000000-0000-0000-0000-000000000000' AND r.session_id<>fence.session_id;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.revoke_location_session(target bigint,person bigint,session_key uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION fulfillment.revoke_location_session(bigint,bigint,uuid) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.start_live_location(subject uuid,target bigint,session_key uuid)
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
    IF EXISTS(SELECT FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person AND session_id=session_key) THEN RETURN 409; END IF;
    IF EXISTS(SELECT FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person AND session_id=session_key)
      THEN RETURN 200; END IF;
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.clear_live_location_session(subject uuid,target bigint,session_key uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.clear_live_location(subject uuid,target bigint)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint;
BEGIN
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    PERFORM 1 FROM commerce.orders WHERE id=target FOR UPDATE;
    PERFORM fulfillment.revoke_location_session(order_id,captain_id,session_id)
      FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person;
    DELETE FROM fulfillment.live_locations WHERE order_id=target AND captain_id=person;
    DELETE FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person;
    RETURN 200;
END;
$$;
-- +goose StatementEnd
-- +goose Down
-- Forward recovery preserves revocations.
