import type { ClientContext } from "../client-context";
import type {
  CancelRideInput,
  RequestRideInput,
  Ride,
  Session,
  TransitionCaptainRideInput,
} from "../contracts";
import { ServiceError } from "../service-error";
import { storeId, validOptionalPrice } from "../validation/primitives";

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

function parseRide(value: unknown): Ride {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new ServiceError(503);
  }
  const r = value as Record<string, unknown>;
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
    typeof r.createdAt !== "string" ||
    typeof r.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as Ride;
}

export function mobilityOperations(context: ClientContext) {
  const { api, headers, bounded } = context;
  return {
    customerRides: (s: Session) =>
      bounded(async (signal): Promise<Ride[]> => {
        const r = await api.GET("/mobility/rides", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseRide);
      }),
    requestRide: (s: Session, body: RequestRideInput) =>
      bounded(async (signal): Promise<Ride> => {
        if (!storeId(body.pickupAreaId) || !storeId(body.dropoffAreaId) || !classes.has(body.vehicleClass)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/mobility/rides", { signal, headers: headers(s), body });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseRide(r.data);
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
      bounded(async (signal): Promise<Ride[]> => {
        const r = await api.GET("/captain/rides", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseRide);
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
