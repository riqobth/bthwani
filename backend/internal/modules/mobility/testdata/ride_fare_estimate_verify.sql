BEGIN;
SET LOCAL ROLE scope_runtime;

DO $$
DECLARE
    short_est jsonb;
    long_est jsonb;
    direct_route jsonb;
    stop_route jsonb;
BEGIN
    IF mobility.estimate_ride_fare(91.0, 44.0, 15.37, 44.19, 'economy') <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for invalid pickup lat';
    END IF;
    IF mobility.estimate_ride_fare(15.36, 44.19, 15.37, 44.19, 'plane') <> '400'::jsonb THEN
        RAISE EXCEPTION 'expected 400 for invalid vehicle class';
    END IF;

    -- Very short ride triggers minimumApplied=true.
    short_est := mobility.estimate_ride_fare(15.3694, 44.1910, 15.3695, 44.1910, 'economy');
    IF (short_est->>'isEstimate')::boolean IS NOT TRUE
       OR (short_est->>'minimumApplied')::boolean IS NOT TRUE
       OR (short_est->>'estimatedTotalMinor')::bigint <> 80000 THEN
        RAISE EXCEPTION 'unexpected short ride estimate: %', short_est;
    END IF;

    -- Longer ride (~3.34 km) uses base + distance > minimum.
    long_est := mobility.estimate_ride_fare(15.3694, 44.1910, 15.3994, 44.1910, 'economy');
    IF (long_est->>'isEstimate')::boolean IS NOT TRUE
       OR (long_est->>'minimumApplied')::boolean IS NOT FALSE
       OR (long_est->>'estimatedTotalMinor')::bigint <= 80000
       OR coalesce(long_est->>'disclaimer', '') = '' THEN
        RAISE EXCEPTION 'unexpected long ride estimate: %', long_est;
    END IF;
    direct_route := mobility.estimate_ride_fare_route(15.3694,44.1910,15.3994,44.1910,NULL,NULL,'economy');
    stop_route := mobility.estimate_ride_fare_route(15.3694,44.1910,15.3994,44.1910,15.3844,44.2050,'economy');
    IF ((stop_route->>'distanceKm')::numeric > (direct_route->>'distanceKm')::numeric) IS NOT TRUE
       OR ((stop_route->>'estimatedTotalMinor')::bigint > (direct_route->>'estimatedTotalMinor')::bigint) IS NOT TRUE
       OR mobility.estimate_ride_fare_route(15.3694,44.1910,15.3994,44.1910,15.3844,NULL,'economy') <> '400'::jsonb THEN
       RAISE EXCEPTION 'intermediate route did not price both full route legs: %, %', direct_route, stop_route;
    END IF;
END;
$$;

ROLLBACK;
