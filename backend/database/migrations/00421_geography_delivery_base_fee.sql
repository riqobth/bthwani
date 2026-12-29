-- +goose Up
-- Serialize first configuration and changes with checkout readers.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION geography.set_service_area_geofence(subject uuid, target_area bigint, p_geometry_kind text, p_center_lat double precision, p_center_lng double precision, p_radius_meters integer, p_polygon_points jsonb, p_base_fee_minor bigint, p_currency text, expected_revision bigint) RETURNS jsonb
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

    SELECT * INTO area_row FROM geography.service_areas WHERE id = target_area FOR UPDATE;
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
CREATE FUNCTION geography.checkout_delivery_base_fee(target_area bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE g geography.service_area_geofences%ROWTYPE;
BEGIN
 PERFORM 1 FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id
 WHERE a.id=target_area AND a.active AND c.active FOR SHARE OF a,c;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO g FROM geography.service_area_geofences WHERE service_area_id=target_area;
 RETURN jsonb_build_object('serviceAreaId',target_area,'baseFeeMinor',g.base_fee_minor,
  'currency',g.currency,'revision',g.revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.checkout_delivery_base_fee(target_area bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION geography.public_delivery_base_fee(target_area bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT jsonb_build_object('serviceAreaId',a.id,'baseFeeMinor',g.base_fee_minor,
  'currency',g.currency,'revision',g.revision::text)
 FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id
 LEFT JOIN geography.service_area_geofences g ON g.service_area_id=a.id
 WHERE a.id=target_area AND a.active AND c.active),'404'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.public_delivery_base_fee(target_area bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.public_delivery_base_fee(target_area bigint) TO scope_runtime;
