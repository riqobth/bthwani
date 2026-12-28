-- +goose Up
-- Permit the read-only ride fare estimate to call the shared distance helper.

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION geography.haversine_meters(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision) RETURNS double precision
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
GRANT ALL ON FUNCTION geography.haversine_meters(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision) TO scope_runtime;
