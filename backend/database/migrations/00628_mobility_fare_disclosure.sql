-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.estimate_ride_fare_route(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_intermediate_lat double precision,p_intermediate_lng double precision,p_vehicle_class text) RETURNS jsonb
 LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog' AS $$
DECLARE meters double precision; km double precision; base_minor bigint; per_km_minor bigint; min_minor bigint;
 distance_minor bigint; total_minor bigint; minimum_applied boolean;
BEGIN
 IF p_pickup_lat IS NULL OR p_pickup_lng IS NULL OR p_pickup_lat NOT BETWEEN -90 AND 90 OR p_pickup_lng NOT BETWEEN -180 AND 180 OR
  p_dropoff_lat IS NULL OR p_dropoff_lng IS NULL OR p_dropoff_lat NOT BETWEEN -90 AND 90 OR p_dropoff_lng NOT BETWEEN -180 AND 180 OR
  (p_intermediate_lat IS NULL) IS DISTINCT FROM (p_intermediate_lng IS NULL) OR
  (p_intermediate_lat IS NOT NULL AND (p_intermediate_lat NOT BETWEEN -90 AND 90 OR p_intermediate_lng NOT BETWEEN -180 AND 180)) OR
  p_vehicle_class IS NULL OR p_vehicle_class NOT IN ('economy','comfort','motorcycle') THEN RETURN '400'::jsonb; END IF;
 IF p_vehicle_class='motorcycle' THEN base_minor:=30000;per_km_minor:=15000;min_minor:=50000;
 ELSIF p_vehicle_class='comfort' THEN base_minor:=80000;per_km_minor:=35000;min_minor:=120000;
 ELSE base_minor:=50000;per_km_minor:=25000;min_minor:=80000; END IF;
 meters:=CASE WHEN p_intermediate_lat IS NULL THEN
  geography.haversine_meters(p_pickup_lat,p_pickup_lng,p_dropoff_lat,p_dropoff_lng)
 ELSE geography.haversine_meters(p_pickup_lat,p_pickup_lng,p_intermediate_lat,p_intermediate_lng)+
  geography.haversine_meters(p_intermediate_lat,p_intermediate_lng,p_dropoff_lat,p_dropoff_lng) END;
 km:=round((meters/1000.0)::numeric,2)::double precision;
 distance_minor:=round((km*per_km_minor)::numeric)::bigint; total_minor:=base_minor+distance_minor;
 minimum_applied:=total_minor<min_minor; total_minor:=greatest(total_minor,min_minor);
 RETURN jsonb_build_object('vehicleClass',p_vehicle_class,'currency','YER','distanceKm',km,'baseFareMinor',base_minor,
  'perKmRateMinor',per_km_minor,'distanceFareMinor',distance_minor,'minimumFareMinor',min_minor,
  'minimumApplied',minimum_applied,'estimatedTotalMinor',total_minor,'isEstimate',true,
  'basisSummary',format('تعرفة أساسية + %s كم × سعر الكيلومتر (مع حد أدنى للرحلة)',km),
  'disclaimer','الأجرة تقديرية حتى اختيار عرض الكابتن. لا تُضاف رسوم انتظار تلقائية.');
END; $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.estimate_ride_fare_route(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_intermediate_lat double precision,p_intermediate_lng double precision,p_vehicle_class text) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.estimate_ride_fare_route(p_pickup_lat double precision,p_pickup_lng double precision,p_dropoff_lat double precision,p_dropoff_lng double precision,p_intermediate_lat double precision,p_intermediate_lng double precision,p_vehicle_class text) TO scope_runtime;
