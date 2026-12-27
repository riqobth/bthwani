export type Point = { latitude: number | null | undefined; longitude: number | null | undefined; label: string };

export function validMapPoint(point: Point): point is Point & { latitude: number; longitude: number } {
  return typeof point.latitude === 'number' && Number.isFinite(point.latitude) &&
    Math.abs(point.latitude) <= 90 && typeof point.longitude === 'number' &&
    Number.isFinite(point.longitude) && Math.abs(point.longitude) <= 180;
}

export function mapLinks(latitude: number, longitude: number, key: string) {
  if (!validMapPoint({ latitude, longitude, label: "" })) throw new RangeError("Invalid map coordinates");
  const coordinates = `${latitude},${longitude}`;
  const external = new URL('https://www.google.com/maps/search/');
  external.search = new URLSearchParams({ api: '1', query: coordinates }).toString();
  const embed = new URL('https://www.google.com/maps/embed/v1/place');
  embed.search = new URLSearchParams({ key, q: coordinates, zoom: '15' }).toString();
  return { external: external.toString(), embed: embed.toString() };
}
