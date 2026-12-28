-- +goose Up
-- Grant EXECUTE on the pure distance helper so STABLE domain callers such as
-- mobility.estimate_ride_fare (#295) can run under scope_runtime without
-- requiring SECURITY DEFINER.
GRANT EXECUTE ON FUNCTION geography.haversine_meters(double precision, double precision, double precision, double precision) TO scope_runtime;
