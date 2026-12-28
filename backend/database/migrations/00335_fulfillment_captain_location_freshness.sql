-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #277: Detect stale/inactive Captain location heartbeats, temporarily
-- exclude affected Captains from automatic dispatch, and surface an alert for
-- both the Captain (with one-tap heartbeat refresh) and Operator.

ALTER TABLE fulfillment.captains
    ADD COLUMN last_heartbeat_at timestamp with time zone,
    ADD COLUMN last_heartbeat_lat double precision,
    ADD COLUMN last_heartbeat_lng double precision,
    ADD COLUMN stale_location_alerted_at timestamp with time zone,
    ADD COLUMN stale_location_excluded boolean NOT NULL DEFAULT false,
    ADD CONSTRAINT captains_last_heartbeat_lat_check CHECK (
        last_heartbeat_lat IS NULL OR (last_heartbeat_lat >= -90 AND last_heartbeat_lat <= 90)
    ),
    ADD CONSTRAINT captains_last_heartbeat_lng_check CHECK (
        last_heartbeat_lng IS NULL OR (last_heartbeat_lng >= -180 AND last_heartbeat_lng <= 180)
    ),
    ADD CONSTRAINT captains_heartbeat_coords_pair CHECK (
        (last_heartbeat_lat IS NULL) = (last_heartbeat_lng IS NULL)
    );

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_freshness_json(c fulfillment.captains, p_threshold_minutes integer) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'captainId', c.person_id,
        'active', c.active,
        'available', (c.active AND c.available_until IS NOT NULL AND c.available_until > clock_timestamp()),
        'lastHeartbeatAt', c.last_heartbeat_at,
        'ageMinutes', CASE
            WHEN c.last_heartbeat_at IS NULL THEN NULL
            ELSE greatest(0, floor(extract(epoch FROM (clock_timestamp() - c.last_heartbeat_at)) / 60.0))::integer
        END,
        'thresholdMinutes', p_threshold_minutes,
        'isStale', (
            c.last_heartbeat_at IS NULL
            OR (clock_timestamp() - c.last_heartbeat_at) >= (p_threshold_minutes * interval '1 minute')
        ),
        'staleLocationExcluded', c.stale_location_excluded,
        'staleLocationAlertedAt', c.stale_location_alerted_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.captain_freshness_json(c fulfillment.captains, p_threshold_minutes integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_captain_heartbeat(subject uuid, p_latitude double precision, p_longitude double precision) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    c fulfillment.captains%ROWTYPE;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_latitude IS NULL OR p_latitude = 'NaN'::double precision OR p_latitude NOT BETWEEN -90 AND 90
       OR p_longitude IS NULL OR p_longitude = 'NaN'::double precision OR p_longitude NOT BETWEEN -180 AND 180 THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT * INTO c
    FROM fulfillment.captains
    WHERE person_id = actor
    FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF NOT c.active THEN RETURN '403'::jsonb; END IF;

    UPDATE fulfillment.captains
    SET last_heartbeat_at = now_ts,
        last_heartbeat_lat = p_latitude,
        last_heartbeat_lng = p_longitude,
        stale_location_excluded = false,
        stale_location_alerted_at = NULL
    WHERE person_id = actor
    RETURNING * INTO c;

    RETURN fulfillment.captain_freshness_json(c, 15);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.record_captain_heartbeat(subject uuid, p_latitude double precision, p_longitude double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.record_captain_heartbeat(subject uuid, p_latitude double precision, p_longitude double precision) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_freshness_status(subject uuid, p_threshold_minutes integer DEFAULT 15) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    threshold integer := greatest(1, least(coalesce(p_threshold_minutes, 15), 120));
    c fulfillment.captains%ROWTYPE;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    SELECT * INTO c
    FROM fulfillment.captains
    WHERE person_id = actor
    FOR SHARE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    RETURN fulfillment.captain_freshness_json(c, threshold);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.get_captain_freshness_status(subject uuid, p_threshold_minutes integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.get_captain_freshness_status(subject uuid, p_threshold_minutes integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.evaluate_stale_captains(subject uuid, p_threshold_minutes integer DEFAULT 15) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    threshold integer := greatest(1, least(coalesce(p_threshold_minutes, 15), 120));
    newly_excluded integer := 0;
    total_stale integer := 0;
    items jsonb;
BEGIN
    IF subject IS NOT NULL THEN
        SELECT o.person_id INTO actor
        FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        WHERE l.provider_subject = subject
        FOR SHARE OF l, o;
        IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
    END IF;

    -- Lock active Captains in deterministic order to avoid deadlocks across concurrent evaluations.
    PERFORM 1
    FROM fulfillment.captains c
    WHERE c.active AND c.available_until IS NOT NULL AND c.available_until > now_ts
    ORDER BY c.person_id
    FOR UPDATE;

    WITH updated AS (
        UPDATE fulfillment.captains c
        SET stale_location_excluded = true,
            stale_location_alerted_at = coalesce(c.stale_location_alerted_at, now_ts)
        WHERE c.active
          AND c.available_until IS NOT NULL
          AND c.available_until > now_ts
          AND (
              c.last_heartbeat_at IS NULL
              OR (now_ts - c.last_heartbeat_at) >= (threshold * interval '1 minute')
          )
          AND NOT c.stale_location_excluded
        RETURNING c.person_id
    )
    SELECT count(*)::integer INTO newly_excluded FROM updated;

    SELECT count(*)::integer,
           coalesce(jsonb_agg(fulfillment.captain_freshness_json(c, threshold) ORDER BY c.person_id), '[]'::jsonb)
    INTO total_stale, items
    FROM fulfillment.captains c
    WHERE c.active
      AND c.available_until IS NOT NULL
      AND c.available_until > now_ts
      AND c.stale_location_excluded;

    RETURN jsonb_build_object(
        'evaluatedAt', now_ts,
        'thresholdMinutes', threshold,
        'newlyExcludedCount', newly_excluded,
        'totalExcludedCount', total_stale,
        'captains', items
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.evaluate_stale_captains(subject uuid, p_threshold_minutes integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.evaluate_stale_captains(subject uuid, p_threshold_minutes integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_stale_captains(subject uuid, p_threshold_minutes integer DEFAULT 15) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    now_ts timestamp with time zone := clock_timestamp();
    threshold integer := greatest(1, least(coalesce(p_threshold_minutes, 15), 120));
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.captain_freshness_json(c, threshold) ORDER BY c.stale_location_excluded DESC, c.last_heartbeat_at ASC NULLS FIRST, c.person_id ASC)
        FROM fulfillment.captains c
        WHERE c.active
          AND c.available_until IS NOT NULL
          AND c.available_until > now_ts
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.list_stale_captains(subject uuid, p_threshold_minutes integer) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_stale_captains(subject uuid, p_threshold_minutes integer) TO scope_runtime;
