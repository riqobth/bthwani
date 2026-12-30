function validAccessNote(value: unknown): boolean {
  return value === undefined || value === null || (typeof value === "string" && value.length <= 160);
}
export function validCoordPair(lat: unknown, lng: unknown): boolean {
  const latEmpty = lat === undefined || lat === null;
  const lngEmpty = lng === undefined || lng === null;
  if (latEmpty && lngEmpty) return true;
  if (latEmpty !== lngEmpty) return false;
  return (
    typeof lat === "number" && Number.isFinite(lat) && lat >= -90 && lat <= 90 &&
    typeof lng === "number" && Number.isFinite(lng) && lng >= -180 && lng <= 180
  );
}
export function validAccessAndPins(r: Record<string, unknown>, requireCoordinates = false): boolean {
  const validPin = (lat: unknown, lng: unknown) =>
    (!requireCoordinates || (lat !== undefined && lat !== null && lng !== undefined && lng !== null)) &&
    validCoordPair(lat, lng);
  return (
    validAccessNote(r.pickupAccessNote) &&
    validAccessNote(r.dropoffAccessNote) &&
    validPin(r.pickupLatitude, r.pickupLongitude) &&
    validPin(r.dropoffLatitude, r.dropoffLongitude)
  );
}
