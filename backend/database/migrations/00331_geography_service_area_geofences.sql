-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #271: Geofence (circle or polygon) delivery zone boundaries and base delivery fees.

CREATE TABLE geography.service_area_geofences (
    service_area_id bigint PRIMARY KEY REFERENCES geography.service_areas(id),
    geometry_kind text NOT NULL CHECK (geometry_kind IN ('circle', 'polygon')),
    center_lat double precision,
    center_lng double precision,
    radius_meters integer,
    polygon_points jsonb,
    base_fee_minor bigint NOT NULL CHECK (base_fee_minor BETWEEN 0 AND 9007199254740991),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    updated_by bigint NOT NULL REFERENCES identity.people(id),
    updated_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT geofence_circle_fields CHECK (
        (geometry_kind <> 'circle') OR (
            center_lat BETWEEN -90 AND 90
            AND center_lng BETWEEN -180 AND 180
            AND radius_meters BETWEEN 50 AND 100000
            AND polygon_points IS NULL
        )
    ),
    CONSTRAINT geofence_polygon_fields CHECK (
        (geometry_kind <> 'polygon') OR (
            center_lat IS NULL
            AND center_lng IS NULL
            AND radius_meters IS NULL
            AND polygon_points IS NOT NULL
            AND jsonb_typeof(polygon_points) = 'array'
            AND jsonb_array_length(polygon_points) BETWEEN 3 AND 64
        )
    )
);

-- +goose StatementBegin
CREATE FUNCTION geography.haversine_meters(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision) RETURNS double precision
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT 2.0 * 6371000.0 * asin(sqrt(least(1.0,
        power(sin(radians(lat2 - lat1) / 2.0), 2)
        + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2.0), 2)
    )));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.haversine_meters(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION geography.point_in_polygon(lat double precision, lng double precision, vertices jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    n integer := jsonb_array_length(vertices);
    i integer;
    j integer;
    yi double precision;
    xi double precision;
    yj double precision;
    xj double precision;
    inside boolean := false;
    eps constant double precision := 1e-9;
    cross_prod double precision;
    on_seg boolean;
    intersect_x double precision;
BEGIN
    IF n IS NULL OR n < 3 THEN
        RETURN false;
    END IF;
    j := n - 1;
    FOR i IN 0..(n - 1) LOOP
        yi := (vertices -> i ->> 'lat')::double precision;
        xi := (vertices -> i ->> 'lng')::double precision;
        yj := (vertices -> j ->> 'lat')::double precision;
        xj := (vertices -> j ->> 'lng')::double precision;

        -- Edge/vertex inclusion check within epsilon
        cross_prod := (lat - yi) * (xj - xi) - (lng - xi) * (yj - yi);
        on_seg := abs(cross_prod) <= eps
            AND lat BETWEEN least(yi, yj) - eps AND greatest(yi, yj) + eps
            AND lng BETWEEN least(xi, xj) - eps AND greatest(xi, xj) + eps;
        IF on_seg THEN
            RETURN true;
        END IF;

        IF ((yi > lat) <> (yj > lat)) THEN
            intersect_x := (xj - xi) * (lat - yi) / (yj - yi) + xi;
            IF lng < intersect_x THEN
                inside := NOT inside;
            END IF;
        END IF;
        j := i;
    END LOOP;
    RETURN inside;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.point_in_polygon(lat double precision, lng double precision, vertices jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION geography.point_in_geofence(lat double precision, lng double precision, g geography.service_area_geofences) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE g.geometry_kind
        WHEN 'circle' THEN geography.haversine_meters(lat, lng, g.center_lat, g.center_lng) <= g.radius_meters::double precision
        WHEN 'polygon' THEN geography.point_in_polygon(lat, lng, g.polygon_points)
        ELSE false
    END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.point_in_geofence(lat double precision, lng double precision, g geography.service_area_geofences) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION geography.geofence_json(g geography.service_area_geofences, a geography.service_areas, c geography.cities) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_strip_nulls(jsonb_build_object(
        'serviceAreaId', g.service_area_id,
        'cityId', c.id,
        'cityName', c.name,
        'serviceAreaName', a.name,
        'geometryKind', g.geometry_kind,
        'centerLat', g.center_lat,
        'centerLng', g.center_lng,
        'radiusMeters', g.radius_meters,
        'polygonPoints', g.polygon_points,
        'baseFeeMinor', g.base_fee_minor,
        'currency', g.currency,
        'revision', g.revision::text
    ));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.geofence_json(g geography.service_area_geofences, a geography.service_areas, c geography.cities) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION geography.list_service_area_geofences(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    items jsonb;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    SELECT coalesce(jsonb_agg(geography.geofence_json(g, a, c)
        ORDER BY c.country_code, c.name COLLATE "C", c.id, a.name COLLATE "C", a.id), '[]'::jsonb)
    INTO items
    FROM geography.service_area_geofences g
    JOIN geography.service_areas a ON a.id = g.service_area_id
    JOIN geography.cities c ON c.id = a.city_id;

    RETURN items;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.list_service_area_geofences(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.list_service_area_geofences(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.set_service_area_geofence(subject uuid, target_area bigint, p_geometry_kind text, p_center_lat double precision, p_center_lng double precision, p_radius_meters integer, p_polygon_points jsonb, p_base_fee_minor bigint, p_currency text, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    area_row geography.service_areas%ROWTYPE;
    city_row geography.cities%ROWTYPE;
    existing geography.service_area_geofences%ROWTYPE;
    saved geography.service_area_geofences%ROWTYPE;
    elem jsonb;
    k text;
    vlat double precision;
    vlng double precision;
    distinct_count integer;
    norm_polygon jsonb := NULL;
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF target_area IS NULL OR target_area < 1
       OR p_geometry_kind NOT IN ('circle', 'polygon')
       OR p_base_fee_minor IS NULL OR p_base_fee_minor < 0 OR p_base_fee_minor > 9007199254740991
       OR p_currency IS NULL OR p_currency !~ '^[A-Z]{3}$'
       OR (expected_revision IS NOT NULL AND expected_revision < 1) THEN
        RETURN '400'::jsonb;
    END IF;

    IF p_geometry_kind = 'circle' THEN
        IF p_center_lat IS NULL OR p_center_lng IS NULL OR p_radius_meters IS NULL
           OR p_center_lat = 'NaN'::double precision OR p_center_lng = 'NaN'::double precision
           OR p_center_lat NOT BETWEEN -90 AND 90
           OR p_center_lng NOT BETWEEN -180 AND 180
           OR p_radius_meters NOT BETWEEN 50 AND 100000
           OR p_polygon_points IS NOT NULL THEN
            RETURN '400'::jsonb;
        END IF;
    ELSE
        IF p_center_lat IS NOT NULL OR p_center_lng IS NOT NULL OR p_radius_meters IS NOT NULL
           OR p_polygon_points IS NULL
           OR jsonb_typeof(p_polygon_points) <> 'array'
           OR jsonb_array_length(p_polygon_points) NOT BETWEEN 3 AND 64 THEN
            RETURN '400'::jsonb;
        END IF;
        FOR elem IN SELECT value FROM jsonb_array_elements(p_polygon_points) LOOP
            IF jsonb_typeof(elem) <> 'object' THEN RETURN '400'::jsonb; END IF;
            FOR k IN SELECT jsonb_object_keys(elem) LOOP
                IF k NOT IN ('lat', 'lng') THEN RETURN '400'::jsonb; END IF;
            END LOOP;
            IF jsonb_typeof(elem->'lat') <> 'number' OR jsonb_typeof(elem->'lng') <> 'number' THEN
                RETURN '400'::jsonb;
            END IF;
            vlat := (elem->>'lat')::double precision;
            vlng := (elem->>'lng')::double precision;
            IF vlat = 'NaN'::double precision OR vlng = 'NaN'::double precision OR vlat NOT BETWEEN -90 AND 90 OR vlng NOT BETWEEN -180 AND 180 THEN
                RETURN '400'::jsonb;
            END IF;
        END LOOP;
        SELECT count(DISTINCT (e->>'lat') || ',' || (e->>'lng'))::integer INTO distinct_count
        FROM jsonb_array_elements(p_polygon_points) e;
        IF distinct_count < 3 THEN RETURN '400'::jsonb; END IF;
        norm_polygon := p_polygon_points;
    END IF;

    SELECT * INTO area_row FROM geography.service_areas WHERE id = target_area FOR SHARE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    SELECT * INTO city_row FROM geography.cities WHERE id = area_row.city_id FOR SHARE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO existing FROM geography.service_area_geofences WHERE service_area_id = target_area FOR UPDATE;
    IF NOT FOUND THEN
        IF expected_revision IS NOT NULL THEN RETURN '409'::jsonb; END IF;
        BEGIN
            INSERT INTO geography.service_area_geofences(
                service_area_id, geometry_kind, center_lat, center_lng, radius_meters,
                polygon_points, base_fee_minor, currency, revision, updated_by, updated_at
            ) VALUES (
                target_area, p_geometry_kind, p_center_lat, p_center_lng, p_radius_meters,
                norm_polygon, p_base_fee_minor, p_currency, 1, actor, clock_timestamp()
            ) RETURNING * INTO saved;
        EXCEPTION WHEN unique_violation THEN
            RETURN '409'::jsonb;
        END;
    ELSE
        IF expected_revision IS DISTINCT FROM existing.revision THEN
            IF expected_revision IS NOT NULL
               AND existing.revision - 1 = expected_revision
               AND existing.geometry_kind = p_geometry_kind
               AND existing.center_lat IS NOT DISTINCT FROM p_center_lat
               AND existing.center_lng IS NOT DISTINCT FROM p_center_lng
               AND existing.radius_meters IS NOT DISTINCT FROM p_radius_meters
               AND existing.polygon_points IS NOT DISTINCT FROM norm_polygon
               AND existing.base_fee_minor = p_base_fee_minor
               AND existing.currency = p_currency THEN
                RETURN geography.geofence_json(existing, area_row, city_row);
            END IF;
            RETURN '409'::jsonb;
        END IF;
        UPDATE geography.service_area_geofences
        SET geometry_kind = p_geometry_kind,
            center_lat = p_center_lat,
            center_lng = p_center_lng,
            radius_meters = p_radius_meters,
            polygon_points = norm_polygon,
            base_fee_minor = p_base_fee_minor,
            currency = p_currency,
            revision = existing.revision + 1,
            updated_by = actor,
            updated_at = clock_timestamp()
        WHERE service_area_id = target_area
        RETURNING * INTO saved;
    END IF;

    RETURN geography.geofence_json(saved, area_row, city_row);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.set_service_area_geofence(subject uuid, target_area bigint, p_geometry_kind text, p_center_lat double precision, p_center_lng double precision, p_radius_meters integer, p_polygon_points jsonb, p_base_fee_minor bigint, p_currency text, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.set_service_area_geofence(subject uuid, target_area bigint, p_geometry_kind text, p_center_lat double precision, p_center_lng double precision, p_radius_meters integer, p_polygon_points jsonb, p_base_fee_minor bigint, p_currency text, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.resolve_delivery_zone(lat double precision, lng double precision, filter_city_id bigint DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    items jsonb;
    match_count integer;
BEGIN
    IF lat IS NULL OR lng IS NULL
       OR lat = 'NaN'::double precision OR lng = 'NaN'::double precision
       OR lat NOT BETWEEN -90 AND 90 OR lng NOT BETWEEN -180 AND 180
       OR (filter_city_id IS NOT NULL AND filter_city_id < 1) THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'serviceAreaId', a.id,
        'cityId', c.id,
        'cityName', c.name,
        'serviceAreaName', a.name,
        'geometryKind', g.geometry_kind,
        'baseFeeMinor', g.base_fee_minor,
        'currency', g.currency,
        'revision', g.revision::text
    ) ORDER BY (CASE WHEN g.geometry_kind = 'polygon' THEN 0 ELSE 1 END),
               coalesce(g.radius_meters, 0) ASC,
               g.base_fee_minor ASC,
               a.id ASC), '[]'::jsonb),
           count(*)::integer
    INTO items, match_count
    FROM geography.service_area_geofences g
    JOIN geography.service_areas a ON a.id = g.service_area_id AND a.active
    JOIN geography.cities c ON c.id = a.city_id AND c.active
    WHERE (filter_city_id IS NULL OR c.id = filter_city_id)
      AND geography.point_in_geofence(lat, lng, g);

    RETURN jsonb_build_object(
        'matched', match_count > 0,
        'latitude', lat,
        'longitude', lng,
        'zones', items
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.resolve_delivery_zone(lat double precision, lng double precision, filter_city_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.resolve_delivery_zone(lat double precision, lng double precision, filter_city_id bigint) TO scope_runtime;
