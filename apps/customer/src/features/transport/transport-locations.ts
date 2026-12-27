export type TransportStop = "pickup" | "dropoff";
export type TransportLocation = {
  areaId: number | undefined;
  address: string;
  accessNote: string;
  latitude: string;
  longitude: string;
};
export type TransportLocations = Record<TransportStop, TransportLocation>;
type ServiceArea = { serviceAreaId: number };
export type TransportAreaRead<T extends ServiceArea> =
  | { status: "loading" | "failed"; areas: [] }
  | { status: "ready"; areas: T[] };

export function emptyTransportLocation(areaId?: number): TransportLocation {
  return { areaId, address: "", accessNote: "", latitude: "", longitude: "" };
}

export function changeTransportLocation(
  current: TransportLocation,
  areaId: number | undefined,
  address: string,
): TransportLocation {
  return current.areaId === areaId && current.address === address
    ? current
    : { ...emptyTransportLocation(areaId), address };
}

export function changeTransportArea(current: TransportLocation, areaId: number): TransportLocation {
  return current.areaId === areaId
    ? current
    : { ...current, areaId, latitude: "", longitude: "" };
}

// A confirmed removal invalidates the area selection while retaining the draft.
export function reconcileTransportLocations(
  locations: TransportLocations,
  areas: readonly ServiceArea[],
  initialize: boolean,
): TransportLocations {
  const reconcile = (current: TransportLocation): TransportLocation => {
    if (current.areaId === undefined)
      return initialize ? { ...current, areaId: areas[0]?.serviceAreaId } : current;
    return areas.some(area => area.serviceAreaId === current.areaId)
      ? current
      : { ...current, areaId: undefined };
  };
  return { pickup: reconcile(locations.pickup), dropoff: reconcile(locations.dropoff) };
}

// An empty list also represents an unavailable or in-flight area read in the UI.
export function hasVerifiedTransportAreas(
  locations: TransportLocations,
  areas: readonly ServiceArea[],
): boolean {
  return [locations.pickup, locations.dropoff].every(
    stop => stop.areaId !== undefined && areas.some(area => area.serviceAreaId === stop.areaId),
  );
}

// A pending request replays its original payload. The server checks eligibility
// for a new request and returns an existing matching request on replay.
export function canSubmitTransportRequest(
  pending: boolean,
  locations: TransportLocations,
  areas: readonly ServiceArea[],
): boolean {
  return pending || hasVerifiedTransportAreas(locations, areas);
}
