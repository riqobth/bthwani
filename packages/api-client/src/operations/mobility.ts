import { parseAssignedVehicle } from '../validation/assigned-vehicle';
import { parseServiceHistory, validateHistoryQuery, type HistoryQuery } from "../validation/service-history";
import type { ClientContext } from "../client-context";
import type {
  CancelRideInput,
  CaptainRide,
  CaptainRideOffer,
  RequestRideInput,
  Ride,
  Session,
  TransitionCaptainRideInput,
} from "../contracts";
import { ServiceError } from "../service-error";
import { isNonNilUuid, storeId, validOptionalPrice } from "../validation/primitives";

const classes = new Set(["economy", "comfort", "motorcycle"]);
const statuses = new Set([
  "requested",
  "assigned",
  "arrived",
  "in_progress",
  "completed",
  "cancelled",
]);
const actions = new Set(["accept", "arrive", "start", "complete"]);
function validAccessNote(value: unknown): boolean {
  return value === undefined || value === null || (typeof value === "string" && value.length <= 160);
}
function validCoordPair(lat: unknown, lng: unknown): boolean {
  const latEmpty = lat === undefined || lat === null;
  const lngEmpty = lng === undefined || lng === null;
  if (latEmpty && lngEmpty) return true;
  if (latEmpty !== lngEmpty) return false;
  return (
    typeof lat === "number" && Number.isFinite(lat) && lat >= -90 && lat <= 90 &&
    typeof lng === "number" && Number.isFinite(lng) && lng >= -180 && lng <= 180
  );
}
function validRideAccessAndPins(r: Record<string, unknown>): boolean {
  return (
    validAccessNote(r.pickupAccessNote) &&
    validAccessNote(r.dropoffAccessNote) &&
    validCoordPair(r.pickupLatitude, r.pickupLongitude) &&
    validCoordPair(r.dropoffLatitude, r.dropoffLongitude)
  );
}

function parseCaptainRide(value: unknown): CaptainRide {
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw new ServiceError(503);
  const r = value as Record<string, unknown>;
  if (r.status !== "requested") {
    if (!storeId(r.captainPersonId)) throw new ServiceError(503);
    return parseRide(value);
  }
  const keys = new Set(["id","status","revision","pickupAreaId","dropoffAreaId","pickupAreaName","dropoffAreaName","vehicleClass","fareMinor","fareCurrency","createdAt","updatedAt"]);
  if (Object.keys(r).some(key => !keys.has(key)) || !storeId(r.id) || !storeId(r.revision) ||
    !storeId(r.pickupAreaId) || !storeId(r.dropoffAreaId) ||
    !(r.pickupAreaName === null || typeof r.pickupAreaName === "string") ||
    !(r.dropoffAreaName === null || typeof r.dropoffAreaName === "string") ||
    typeof r.vehicleClass !== "string" || !classes.has(r.vehicleClass) ||
    !validOptionalPrice(r.fareMinor, r.fareCurrency) ||
    typeof r.createdAt !== "string" || typeof r.updatedAt !== "string") throw new ServiceError(503);
  return value as CaptainRideOffer;
}

function parseRide(value: unknown): Ride {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new ServiceError(503);
  }
  const r = value as Record<string, unknown>;
  const assignedVehicle = parseAssignedVehicle(r.assignedVehicle);
  if (assignedVehicle && r.status === 'requested') throw new ServiceError(503);
  if (
    !storeId(r.id) ||
    !storeId(r.customerPersonId) ||
    !storeId(r.pickupAreaId) ||
    !storeId(r.dropoffAreaId) ||
    !storeId(r.revision) ||
    typeof r.pickupAddress !== "string" ||
    typeof r.dropoffAddress !== "string" ||
    typeof r.vehicleClass !== "string" ||
    !classes.has(r.vehicleClass) ||
    typeof r.status !== "string" ||
    !statuses.has(r.status) ||
    !validOptionalPrice(r.fareMinor, r.fareCurrency) ||
    (r.fareApproved !== undefined && typeof r.fareApproved !== "boolean") ||
    (r.fareApproved === true && (r.fareMinor == null || !r.fareCurrency)) ||
    (r.rating != null && (!Number.isInteger(r.rating) || (r.rating as number) < 1 || (r.rating as number) > 5 || r.status !== "completed")) ||
    !validRideAccessAndPins(r) ||
    typeof r.createdAt !== "string" ||
    typeof r.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as Ride;
}

export function mobilityOperations(context: ClientContext) {
  const { api, headers, bounded, writeHeaders } = context;
  return {
    customerRideHistory: (s: Session, query: HistoryQuery = {}) =>
      bounded(async (signal) => {
        validateHistoryQuery(query);
        const r = await api.GET("/mobility/rides/history", { signal, headers: headers(s), params: { query } });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseServiceHistory(r.data, parseRide, ["completed","cancelled"], query);
      }),
    customerRides: (s: Session) =>
      bounded(async (signal): Promise<Ride[]> => {
        const r = await api.GET("/mobility/rides", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseRide);
      }),
    requestRide: (s: Session, body: RequestRideInput) =>
      bounded(async (signal): Promise<Ride> => {
        if (!storeId(body.pickupAreaId) || !storeId(body.dropoffAreaId) || !classes.has(body.vehicleClass) ||
          !validRideAccessAndPins(body as unknown as Record<string, unknown>) ||
          (body.requestId !== undefined && !isNonNilUuid(body.requestId))) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/mobility/rides", { signal, headers: writeHeaders(s), body });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseRide(r.data);
      }),
    getRideSubmission: (s: Session, requestId: string) =>
      bounded(async (signal): Promise<Ride | null> => {
        if (!isNonNilUuid(requestId)) throw new ServiceError(400);
        const r = await api.GET("/mobility/rides/submissions/{requestId}", {
          signal, headers: writeHeaders(s), params: { path: { requestId } },
        });
        if (r.response.status === 404) return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseRide(r.data);
      }),
    approveCustomerRideFare: (s: Session, id: number, revision: number) =>
      bounded(async (signal): Promise<Ride> => {
        if (!storeId(id) || !storeId(revision)) throw new ServiceError(400);
        const r = await api.POST("/mobility/rides/{id}/approve-fare", {
          signal, headers: writeHeaders(s), params: { path: { id } }, body: { revision },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseRide(r.data);
        if (receipt.id !== id || receipt.fareApproved !== true || receipt.revision <= revision) throw new ServiceError(503);
        return receipt;
      }),
    quoteOperatorRide: (s: Session, id: number, revision: number, fareMinor: number, fareCurrency: string) =>
      bounded(async (signal): Promise<Ride> => {
        if (!storeId(id) || !storeId(revision) || !Number.isSafeInteger(fareMinor) || fareMinor < 0 ||
          !/^[A-Z]{3}$/.test(fareCurrency)) throw new ServiceError(400);
        const r = await api.POST("/operator/mobility/rides/{id}/quote", {
          signal, headers: writeHeaders(s), params: { path: { id } }, body: { revision, fareMinor, fareCurrency },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseRide(r.data);
        if (receipt.id !== id || receipt.fareMinor !== fareMinor || receipt.fareCurrency !== fareCurrency ||
          receipt.fareApproved !== false || receipt.revision <= revision) throw new ServiceError(503);
        return receipt;
      }),
    rateCustomerRide: (s: Session, id: number, rating: number) =>
      bounded(async (signal): Promise<Ride> => {
        if (!storeId(id) || !Number.isInteger(rating) || rating < 1 || rating > 5) throw new ServiceError(400);
        const r = await api.POST("/mobility/rides/{id}/rating", {
          signal, headers: writeHeaders(s), params: { path: { id } }, body: { rating },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseRide(r.data);
        if (receipt.id !== id || receipt.status !== "completed" || receipt.rating !== rating) throw new ServiceError(503);
        return receipt;
      }),
    cancelCustomerRide: (s: Session, id: number, body: CancelRideInput) =>
      bounded(async (signal): Promise<Ride> => {
        if (!storeId(id) || !storeId(body.revision)) throw new ServiceError(400);
        const r = await api.POST("/mobility/rides/{id}/cancel", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseRide(r.data);
        if (receipt.id !== id) throw new ServiceError(503);
        return receipt;
      }),
    captainRides: (s: Session) =>
      bounded(async (signal): Promise<CaptainRide[]> => {
        const r = await api.GET("/captain/rides", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseCaptainRide);
      }),
    transitionCaptainRide: (s: Session, id: number, body: TransitionCaptainRideInput) =>
      bounded(async (signal): Promise<Ride> => {
        if (!storeId(id) || !storeId(body.revision) || !actions.has(body.action)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/captain/rides/{id}/transition", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseRide(r.data);
        if (receipt.id !== id) throw new ServiceError(503);
        return receipt;
      }),
    operatorRides: (s: Session) =>
      bounded(async (signal): Promise<Ride[]> => {
        const r = await api.GET("/operator/mobility/rides", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseRide);
      }),
  };
}
