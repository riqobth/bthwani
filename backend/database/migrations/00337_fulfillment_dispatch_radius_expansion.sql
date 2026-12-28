-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #276: Gradual search radius expansion for unclaimed offered deliveries.
-- Reuses geography.haversine_meters (#271) and excludes stale Captains (#277).
-- Never exposes raw Captain GPS coordinates.

CREATE TABLE fulfillment.dispatch_search_rings (
    order_id bigint PRIMARY KEY REFERENCES fulfillment.deliveries(order_id),
    base_radius_meters integer NOT NULL DEFAULT 2000 CHECK (base_radius_meters BETWEEN 500 AND 10000),
    step_meters integer NOT NULL DEFAULT 1500 CHECK (step_meters BETWEEN 500 AND 10000),
    max_radius_meters integer NOT NULL DEFAULT 10000 CHECK (
        max_radius_meters BETWEEN 500 AND 30000
        AND max_radius_meters >= base_radius_meters
    ),
    expansion_step integer NOT NULL DEFAULT 0 CHECK (expansion_step BETWEEN 0 AND 10),
    current_radius_meters integer NOT NULL CHECK (
        current_radius_meters BETWEEN 500 AND 30000
        AND current_radius_meters <= max_radius_meters
    ),
    origin_latitude double precision NOT NULL CHECK (origin_latitude BETWEEN -90 AND 90),
    origin_longitude double precision NOT NULL CHECK (origin_longitude BETWEEN -180 AND 180),
    last_expanded_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    expanded_by bigint REFERENCES identity.people(id),
    revision integer NOT NULL DEFAULT 1 CHECK (revision >= 1)
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.dispatch_radius_snapshot(r fulfillment.dispatch_search_rings) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    WITH eligible AS (
        SELECT c.person_id AS captain_id,
               round(geography.haversine_meters(r.origin_latitude, r.origin_longitude, c.last_heartbeat_lat, c.last_heartbeat_lng))::integer AS distance_meters
        FROM fulfillment.captains c
        WHERE c.active
          AND c.available_until IS NOT NULL
          AND c.available_until > clock_timestamp()
          AND NOT c.stale_location_excluded
          AND c.last_heartbeat_lat IS NOT NULL
          AND c.last_heartbeat_lng IS NOT NULL
          AND geography.haversine_meters(r.origin_latitude, r.origin_longitude, c.last_heartbeat_lat, c.last_heartbeat_lng) <= r.current_radius_meters
        ORDER BY distance_meters ASC, c.person_id ASC
        LIMIT 25
    )
    SELECT jsonb_build_object(
        'orderId', r.order_id,
        'baseRadiusMeters', r.base_radius_meters,
        'stepMeters', r.step_meters,
        'maxRadiusMeters', r.max_radius_meters,
        'expansionStep', r.expansion_step,
        'currentRadiusMeters', r.current_radius_meters,
        'atMaxRadius', (r.current_radius_meters >= r.max_radius_meters),
        'lastExpandedAt', r.last_expanded_at,
        'revision', r.revision,
        'matchedCaptainCount', (SELECT count(*)::integer FROM eligible),
        'candidates', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'captainId', e.captain_id,
                'distanceMeters', e.distance_meters
            ) ORDER BY e.distance_meters ASC, e.captain_id ASC)
            FROM eligible e
        ), '[]'::jsonb)
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.dispatch_radius_snapshot(r fulfillment.dispatch_search_rings) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_dispatch_radius_state(subject uuid, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    r fulfillment.dispatch_search_rings%ROWTYPE;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_order_id IS NULL OR p_order_id < 1 THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO r
    FROM fulfillment.dispatch_search_rings
    WHERE order_id = p_order_id;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    RETURN fulfillment.dispatch_radius_snapshot(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_dispatch_radius_state(subject uuid, p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_dispatch_radius_state(subject uuid, p_order_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.expand_dispatch_radius(subject uuid, p_order_id bigint, p_origin_lat double precision, p_origin_lng double precision, p_base_radius_meters integer DEFAULT 2000, p_step_meters integer DEFAULT 1500, p_max_radius_meters integer DEFAULT 10000) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    base_m integer := coalesce(p_base_radius_meters, 2000);
    step_m integer := coalesce(p_step_meters, 1500);
    max_m integer := coalesce(p_max_radius_meters, 10000);
    d fulfillment.deliveries%ROWTYPE;
    r fulfillment.dispatch_search_rings%ROWTYPE;
    next_radius integer;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_order_id IS NULL OR p_order_id < 1
       OR p_origin_lat IS NULL OR p_origin_lat = 'NaN'::double precision OR p_origin_lat NOT BETWEEN -90 AND 90
       OR p_origin_lng IS NULL OR p_origin_lng = 'NaN'::double precision OR p_origin_lng NOT BETWEEN -180 AND 180
       OR base_m NOT BETWEEN 500 AND 10000
       OR step_m NOT BETWEEN 500 AND 10000
       OR max_m NOT BETWEEN 500 AND 30000
       OR max_m < base_m THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO d
    FROM fulfillment.deliveries
    WHERE order_id = p_order_id
    FOR SHARE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF d.stage <> 'offered' THEN
        RETURN '409'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.dispatch_ring:' || p_order_id::text, 0));

    SELECT * INTO r
    FROM fulfillment.dispatch_search_rings
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        INSERT INTO fulfillment.dispatch_search_rings (
            order_id, base_radius_meters, step_meters, max_radius_meters,
            expansion_step, current_radius_meters,
            origin_latitude, origin_longitude,
            last_expanded_at, expanded_by, revision
        ) VALUES (
            p_order_id, base_m, step_m, max_m,
            0, base_m,
            p_origin_lat, p_origin_lng,
            now_ts, actor, 1
        )
        RETURNING * INTO r;
    ELSE
        IF r.current_radius_meters >= r.max_radius_meters OR r.expansion_step >= 10 THEN
            RETURN '409'::jsonb;
        END IF;
        next_radius := least(r.max_radius_meters, r.current_radius_meters + r.step_meters);
        UPDATE fulfillment.dispatch_search_rings
        SET expansion_step = expansion_step + 1,
            current_radius_meters = next_radius,
            last_expanded_at = now_ts,
            expanded_by = actor,
            revision = revision + 1
        WHERE order_id = p_order_id
        RETURNING * INTO r;
    END IF;

    RETURN fulfillment.dispatch_radius_snapshot(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.expand_dispatch_radius(subject uuid, p_order_id bigint, p_origin_lat double precision, p_origin_lng double precision, p_base_radius_meters integer, p_step_meters integer, p_max_radius_meters integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.expand_dispatch_radius(subject uuid, p_order_id bigint, p_origin_lat double precision, p_origin_lng double precision, p_base_radius_meters integer, p_step_meters integer, p_max_radius_meters integer) TO scope_runtime;
