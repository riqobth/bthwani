-- +goose Up
SET LOCAL check_function_bodies = off;

-- Decision #295: Transparent ride fare estimate breakdown before selecting a
-- Captain offer (Namma Yatri pattern). Pure read-only calculation reusing
-- geography.haversine_meters (#271); explicitly flagged as an estimate with no
-- mutation or commercial rate lock.

-- +goose StatementBegin
CREATE FUNCTION mobility.estimate_ride_fare(p_pickup_lat double precision, p_pickup_lng double precision, p_dropoff_lat double precision, p_dropoff_lng double precision, p_vehicle_class text DEFAULT 'economy') RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    dist_m double precision;
    dist_km double precision;
    base_minor bigint;
    per_km_minor bigint;
    min_minor bigint;
    dist_fare_minor bigint;
    raw_total bigint;
    est_total bigint;
    min_applied boolean;
BEGIN
    IF p_pickup_lat IS NULL OR p_pickup_lat = 'NaN'::double precision OR p_pickup_lat NOT BETWEEN -90 AND 90
       OR p_pickup_lng IS NULL OR p_pickup_lng = 'NaN'::double precision OR p_pickup_lng NOT BETWEEN -180 AND 180
       OR p_dropoff_lat IS NULL OR p_dropoff_lat = 'NaN'::double precision OR p_dropoff_lat NOT BETWEEN -90 AND 90
       OR p_dropoff_lng IS NULL OR p_dropoff_lng = 'NaN'::double precision OR p_dropoff_lng NOT BETWEEN -180 AND 180
       OR p_vehicle_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
        RETURN '400'::jsonb;
    END IF;

    -- Illustrative deterministic estimate bands by canonical vehicle class (synthetic/non-binding).
    IF p_vehicle_class = 'motorcycle' THEN
        base_minor := 30000;
        per_km_minor := 15000;
        min_minor := 50000;
    ELSIF p_vehicle_class = 'comfort' THEN
        base_minor := 80000;
        per_km_minor := 35000;
        min_minor := 120000;
    ELSE
        base_minor := 50000;
        per_km_minor := 25000;
        min_minor := 80000;
    END IF;

    dist_m := geography.haversine_meters(p_pickup_lat, p_pickup_lng, p_dropoff_lat, p_dropoff_lng);
    dist_km := round((dist_m / 1000.0)::numeric, 2)::double precision;
    dist_fare_minor := round((dist_km * per_km_minor)::numeric)::bigint;
    raw_total := base_minor + dist_fare_minor;
    min_applied := raw_total < min_minor;
    est_total := greatest(raw_total, min_minor);

    RETURN jsonb_build_object(
        'vehicleClass', p_vehicle_class,
        'currency', 'YER',
        'distanceKm', dist_km,
        'baseFareMinor', base_minor,
        'perKmRateMinor', per_km_minor,
        'distanceFareMinor', dist_fare_minor,
        'minimumFareMinor', min_minor,
        'minimumApplied', min_applied,
        'estimatedTotalMinor', est_total,
        'isEstimate', true,
        'basisSummary', format('تعرفة أساسية + %s كم × سعر الكيلومتر (مع حد أدنى للرحلة)', dist_km),
        'disclaimer', 'الأجرة تقديرية قبل اختيار عرض الكابتن وقد تختلف حسب المسار الفعلي والانتظار.'
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.estimate_ride_fare(p_pickup_lat double precision, p_pickup_lng double precision, p_dropoff_lat double precision, p_dropoff_lng double precision, p_vehicle_class text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.estimate_ride_fare(p_pickup_lat double precision, p_pickup_lng double precision, p_dropoff_lat double precision, p_dropoff_lng double precision, p_vehicle_class text) TO scope_runtime;
