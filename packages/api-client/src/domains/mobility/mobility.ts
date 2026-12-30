import { validAccessAndPins, validCoordPair } from '../geography/access-location-validation';
import { rideFareEstimateOperations } from './fare-estimate';
import {passengerTrackingOperations} from './passenger-tracking';
import { parseRideDestinationChange, rideDestinationOperations } from './ride-destination';
import {rideOfferOperations,parseRideFareOffer} from './ride-offers';
import { parseAssignedVehicle } from '../fulfillment/assigned-vehicle-validation';
import { parseServiceHistory, validateHistoryQuery, type HistoryQuery } from "../../validation/service-history";
import type { ClientContext } from "../../client-context";
import type {CancelRideInput,CaptainRide,CaptainRideOffer,RequestRideInput,Ride,TransitionCaptainRideInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { isNonNilUuid, storeId, validOptionalPrice, record, validDraftText } from "../../validation/primitives";

const classes = new Set(["economy", "comfort", "motorcycle"]);
const statuses = new Set([
  "requested",
  "assigned",
  "arrived",
  "in_progress",
  "completed",
  "cancelled",
]);
const actions = new Set(["arrive", "start", "complete"]);
function validIntermediateStop(value: unknown): boolean {
  if (value == null) return true;
  if (!record(value) || Array.isArray(value) || Object.keys(value).some(key => !['areaId','address','accessNote','latitude','longitude'].includes(key)) ||
    !storeId(value.areaId) || typeof value.address !== 'string' || !value.address.trim() || value.address !== value.address.trim() ||
    Array.from(value.address).length > 240 || !validDraftText(value.address) ||
    (value.accessNote != null && (typeof value.accessNote !== 'string' || value.accessNote !== value.accessNote.trim() || !value.accessNote || Array.from(value.accessNote).length > 160 || !validDraftText(value.accessNote)))) return false;
  return value.latitude != null && value.longitude != null && validCoordPair(value.latitude, value.longitude);
}
function parseCaptainRide(value: unknown): CaptainRide {
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw new ServiceError(503);
  const r = value as Record<string, unknown>;
  if (r.status !== "requested") {
    if (!storeId(r.captainPersonId)) throw new ServiceError(503);
    return parseRide(value);
  }
  const keys = new Set(["id","status","revision","pickupAreaId","dropoffAreaId","pickupAreaName","dropoffAreaName","intermediateAreaId","intermediateAreaName","vehicleClass","fareMinor","fareCurrency","createdAt","updatedAt","offerEstimateMinor","offerCeilingMinor","offerCurrency","myOffer"]);
  if (Object.keys(r).some(key => !keys.has(key)) || !storeId(r.id) || !storeId(r.revision) ||
    !storeId(r.pickupAreaId) || !storeId(r.dropoffAreaId) ||
    !(r.pickupAreaName === null || typeof r.pickupAreaName === "string") ||
    !(r.dropoffAreaName === null || typeof r.dropoffAreaName === "string") ||
    !(r.intermediateAreaId === null || storeId(r.intermediateAreaId)) ||
    !(r.intermediateAreaName === null || typeof r.intermediateAreaName === "string") ||
    ((r.intermediateAreaId === null) !== (r.intermediateAreaName === null)) ||
    typeof r.vehicleClass !== "string" || !classes.has(r.vehicleClass) ||
    !validOptionalPrice(r.fareMinor, r.fareCurrency) ||
    !storeId(r.offerEstimateMinor) || !storeId(r.offerCeilingMinor) || r.offerCeilingMinor<r.offerEstimateMinor ||
    r.offerCurrency!=='YER' || (r.myOffer!==null && !parseRideFareOffer(r.myOffer,r.id)) ||
    typeof r.createdAt !== "string" || typeof r.updatedAt !== "string") throw new ServiceError(503);
  return value as CaptainRideOffer;
}

function parseRide(value: unknown): Ride {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new ServiceError(503);
  }
  const r = value as Record<string, unknown>;
  const assignedVehicle = parseAssignedVehicle(r.assignedVehicle);
  if (r.destinationChange != null) {
    if (!storeId(r.id)) throw new ServiceError(503);
    parseRideDestinationChange(r.destinationChange, r.id);
  }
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
    !validIntermediateStop(r.intermediateStop) ||
    !validAccessAndPins(r, r.intermediateStop != null) ||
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
          !validIntermediateStop(body.intermediateStop) ||
          !validAccessAndPins(body as unknown as Record<string, unknown>, body.intermediateStop != null) ||
          !isNonNilUuid(body.requestId)) {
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
    ...rideFareEstimateOperations(context),
    ...rideOfferOperations(context,parseRide),
    ...rideDestinationOperations(context),
    ...passengerTrackingOperations(context),
  };
}
