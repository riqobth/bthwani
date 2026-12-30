-- +goose Up
-- A stop requires a complete route so its fare can be calculated before confirmation.
ALTER TABLE mobility.rides ADD CONSTRAINT rides_intermediate_route_coordinates_check CHECK (
 intermediate_area_id IS NULL OR (pickup_latitude IS NOT NULL AND pickup_longitude IS NOT NULL
  AND intermediate_latitude IS NOT NULL AND intermediate_longitude IS NOT NULL
  AND dropoff_latitude IS NOT NULL AND dropoff_longitude IS NOT NULL)
);
