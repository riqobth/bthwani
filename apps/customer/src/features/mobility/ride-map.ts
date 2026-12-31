export type RideMapCoordinate = { latitude: number; longitude: number };

export function rideMapCameraCenter(
  points: readonly RideMapCoordinate[],
  fallback: RideMapCoordinate,
): { coordinates: RideMapCoordinate; zoom: number } {
  if (points.length === 0) return { coordinates: fallback, zoom: 12 };
  const coordinates = points.reduce(
    (total, point) => ({
      latitude: total.latitude + point.latitude / points.length,
      longitude: total.longitude + point.longitude / points.length,
    }),
    { latitude: 0, longitude: 0 },
  );
  return { coordinates, zoom: points.length > 1 ? 11 : 14 };
}
