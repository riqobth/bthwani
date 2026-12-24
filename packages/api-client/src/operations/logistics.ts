import { parseAssignedVehicle } from '../validation/assigned-vehicle';
import { parseServiceHistory, validateHistoryQuery, type HistoryQuery } from "../validation/service-history";
import type { ClientContext } from "../client-context";
import type {
  CaptainParcel,
  CaptainParcelOffer,
  CancelParcelInput,
  CreateParcelRequestInput,
  ParcelExceptionReason,
  ParcelRequest,
  ReportCaptainParcelExceptionInput,
  ResolveOperatorParcelExceptionInput,
  Session,
  TransitionCaptainParcelInput,
  UpdateOperatorParcelInput,
} from "../contracts";
import { ServiceError } from "../service-error";
import { isNonNilUuid, storeId, validOptionalPrice } from "../validation/primitives";

const statuses = new Set([
  "requested",
  "quoted",
  "accepted",
  "in_transit",
  "exception",
  "delivered",
  "returned",
  "cancelled",
]);
const exceptionReasons = new Set<string>([
  "recipient_unavailable",
  "invalid_address",
  "recipient_refused",
  "damaged",
  "other",
]);
const itemTypes = new Set(["documents", "food", "electronics", "clothing", "other"]);
const sizeClasses = new Set(["small", "medium", "large", "oversized"]);
const captainActions = new Set(["accept", "pickup", "retry_delivery", "mark_returned"]);
function validPayloadAttributes(r: Record<string, unknown>): boolean {
  return (
    (r.itemType === undefined || r.itemType === null || (typeof r.itemType === "string" && itemTypes.has(r.itemType))) &&
    (r.sizeClass === undefined || r.sizeClass === null || (typeof r.sizeClass === "string" && sizeClasses.has(r.sizeClass))) &&
    (r.weightGrams === undefined || r.weightGrams === null || (typeof r.weightGrams === "number" && Number.isInteger(r.weightGrams) && r.weightGrams >= 1 && r.weightGrams <= 500000)) &&
    (r.fragile === undefined || typeof r.fragile === "boolean")
  );
}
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
function validRequiredCoordPair(lat: unknown, lng: unknown): boolean {
  return lat !== undefined && lat !== null && lng !== undefined && lng !== null && validCoordPair(lat, lng);
}
function validAccessAndPins(r: Record<string, unknown>): boolean {
  return (
    validAccessNote(r.pickupAccessNote) &&
    validAccessNote(r.dropoffAccessNote) &&
    validCoordPair(r.pickupLatitude, r.pickupLongitude) &&
    validCoordPair(r.dropoffLatitude, r.dropoffLongitude)
  );
}
function validParcelCreationAccessAndPins(r: Record<string, unknown>): boolean {
  return (
    validAccessNote(r.pickupAccessNote) &&
    validAccessNote(r.dropoffAccessNote) &&
    validRequiredCoordPair(r.pickupLatitude, r.pickupLongitude) &&
    validRequiredCoordPair(r.dropoffLatitude, r.dropoffLongitude)
  );
}
function validQuoteExpiry(value:unknown):boolean {
  return value===undefined||value===null||typeof value==="string"&&Number.isFinite(Date.parse(value));
}
function validCommittedPolicy(r:Record<string,unknown>):boolean {
  const reasons=r.parcelPolicyReturnReasons;
  if(r.parcelPolicyVersion===null)return reasons===null;
  return storeId(r.parcelPolicyVersion)&&Array.isArray(reasons)&&reasons.length<=exceptionReasons.size&&
    reasons.every(reason=>typeof reason==="string"&&exceptionReasons.has(reason))&&new Set(reasons).size===reasons.length;
}

function parseCaptainParcel(value: unknown): CaptainParcel {
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw new ServiceError(503);
  const r = value as Record<string, unknown>;
  if (r.status === "in_transit") {
    const { handoffCode, ...parcel } = r;
    if (!storeId(parcel.captainPersonId) || typeof handoffCode !== "string" || !/^[0-9a-f]{8}$/.test(handoffCode))
      throw new ServiceError(503);
    parseParcel(parcel);
    return value as CaptainParcel;
  }
  if ("handoffCode" in r) throw new ServiceError(503);
  if (r.status !== "quoted") {
    if (!storeId(r.captainPersonId)) throw new ServiceError(503);
    return parseParcel(value);
  }
  const keys = new Set(["id","status","revision","pickupAreaId","dropoffAreaId","pickupAreaName","dropoffAreaName","itemType","sizeClass","weightGrams","fragile","quoteMinor","quoteCurrency","quoteExpiresAt","createdAt","updatedAt"]);
  if (Object.keys(r).some(key => !keys.has(key)) || !storeId(r.id) || !storeId(r.revision) ||
    !storeId(r.pickupAreaId) || !storeId(r.dropoffAreaId) ||
    !(r.pickupAreaName === null || typeof r.pickupAreaName === "string") ||
    !(r.dropoffAreaName === null || typeof r.dropoffAreaName === "string") ||
    !validPayloadAttributes(r) ||
    !validOptionalPrice(r.quoteMinor,r.quoteCurrency) || !validQuoteExpiry(r.quoteExpiresAt) || r.quoteMinor === null || r.quoteMinor === undefined ||
    typeof r.createdAt !== "string" || typeof r.updatedAt !== "string") throw new ServiceError(503);
  return value as CaptainParcelOffer;
}

function parseParcel(value: unknown): ParcelRequest {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new ServiceError(503);
  }
  const r = value as Record<string, unknown>;
  const assignedVehicle = parseAssignedVehicle(r.assignedVehicle);
  if (assignedVehicle && r.status === 'quoted') throw new ServiceError(503);
  if (
    "handoffCode" in r ||
    !storeId(r.id) ||
    !storeId(r.customerPersonId) ||
    (r.captainPersonId !== undefined && r.captainPersonId !== null && !storeId(r.captainPersonId)) ||
    !storeId(r.pickupAreaId) ||
    !storeId(r.dropoffAreaId) ||
    (r.quoteApproved !== undefined && typeof r.quoteApproved !== "boolean") ||
    !storeId(r.revision) ||
    typeof r.pickupAddress !== "string" ||
    typeof r.dropoffAddress !== "string" ||
    typeof r.recipientName !== "string" ||
    typeof r.parcelDescription !== "string" ||
    typeof r.status !== "string" ||
    !statuses.has(r.status) ||
    !validPayloadAttributes(r) ||
    !validCommittedPolicy(r) ||
    !validAccessAndPins(r) ||
    !validOptionalPrice(r.quoteMinor, r.quoteCurrency) ||
    !validQuoteExpiry(r.quoteExpiresAt) ||
    (r.exceptionReason !== undefined && r.exceptionReason !== null && (typeof r.exceptionReason !== "string" || !exceptionReasons.has(r.exceptionReason))) ||
    (r.exceptionNote !== undefined && typeof r.exceptionNote !== "string") ||
    (r.exceptionCount !== undefined && (typeof r.exceptionCount !== "number" || !Number.isInteger(r.exceptionCount) || r.exceptionCount < 0)) ||
    !validQuoteExpiry(r.exceptionAt) ||
    (r.status === "quoted" && (r.quoteMinor === null || r.quoteMinor === undefined)) ||
    typeof r.operatorNote !== "string" ||
    typeof r.createdAt !== "string" ||
    typeof r.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as ParcelRequest;
}

export function logisticsOperations(context: ClientContext) {
  const { api, headers, bounded, writeHeaders } = context;
  return {
    customerParcelHistory: (s: Session, query: HistoryQuery = {}) =>
      bounded(async (signal) => {
        validateHistoryQuery(query);
        const r = await api.GET("/logistics/parcels/history", { signal, headers: headers(s), params: { query } });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseServiceHistory(r.data, parseParcel, ["delivered","returned","cancelled"], query);
      }),
    customerParcels: (s: Session) =>
      bounded(async (signal): Promise<ParcelRequest[]> => {
        const r = await api.GET("/logistics/parcels", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseParcel);
      }),
    getParcelSubmission: (s: Session, requestId: string) =>
      bounded(async (signal): Promise<ParcelRequest | null> => {
        if (!isNonNilUuid(requestId)) throw new ServiceError(400);
        const r = await api.GET("/logistics/parcels/submissions/{requestId}", {
          signal,
          headers: writeHeaders(s),
          params: { path: { requestId } },
        });
        if (r.response.status === 404) return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseParcel(r.data);
      }),
    createParcelRequest: (s: Session, body: CreateParcelRequestInput) =>
      bounded(async (signal): Promise<ParcelRequest> => {
        if (!storeId(body.pickupAreaId) || !storeId(body.dropoffAreaId) ||
          !validPayloadAttributes(body as unknown as Record<string, unknown>) ||
          !validParcelCreationAccessAndPins(body as unknown as Record<string, unknown>) ||
          (body.requestId !== undefined && !isNonNilUuid(body.requestId))) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/logistics/parcels", {
          signal,
          headers: writeHeaders(s),
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseParcel(r.data);
        if (receipt.pickupLatitude !== body.pickupLatitude || receipt.pickupLongitude !== body.pickupLongitude ||
          receipt.dropoffLatitude !== body.dropoffLatitude || receipt.dropoffLongitude !== body.dropoffLongitude)
          throw new ServiceError(503);
        return receipt;
      }),
    approveCustomerParcelQuote: (s: Session, id: number, revision: number) =>
      bounded(async (signal): Promise<ParcelRequest> => {
        if (!storeId(id) || !storeId(revision)) throw new ServiceError(400);
        const r = await api.POST("/logistics/parcels/{id}/approve-quote", {
          signal, headers: writeHeaders(s), params: { path: { id } }, body: { revision },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseParcel(r.data);
        if (receipt.id !== id || receipt.quoteApproved !== true || receipt.revision <= revision) throw new ServiceError(503);
        return receipt;
      }),
    confirmCustomerParcelDelivery: (s: Session, id: number, revision: number, handoffCode: string) =>
      bounded(async (signal): Promise<ParcelRequest> => {
        if (!storeId(id) || !storeId(revision) || !/^[0-9a-f]{8}$/.test(handoffCode)) throw new ServiceError(400);
        const r = await api.POST("/logistics/parcels/{id}/confirm-delivery", {
          signal, headers: writeHeaders(s), params: { path: { id } }, body: { revision, handoffCode },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseParcel(r.data);
        if (receipt.id !== id || receipt.status !== "delivered" || receipt.revision !== revision + 1)
          throw new ServiceError(503);
        return receipt;
      }),
    cancelCustomerParcel: (s: Session, id: number, body: CancelParcelInput) =>
      bounded(async (signal): Promise<ParcelRequest> => {
        if (!storeId(id) || !storeId(body.revision)) throw new ServiceError(400);
        const r = await api.POST("/logistics/parcels/{id}/cancel", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseParcel(r.data);
        if (receipt.id !== id) throw new ServiceError(503);
        return receipt;
      }),
    operatorParcels: (s: Session) =>
      bounded(async (signal): Promise<ParcelRequest[]> => {
        const r = await api.GET("/operator/logistics/parcels", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseParcel);
      }),
    updateOperatorParcel: (s: Session, id: number, body: UpdateOperatorParcelInput) =>
      bounded(async (signal): Promise<ParcelRequest> => {
        if (!storeId(id) || !storeId(body.revision)) throw new ServiceError(400);
        if (body.status === "quoted" && (body.quoteMinor === null || body.quoteMinor === undefined || !body.quoteCurrency)) {
          throw new ServiceError(400);
        }
        if (!validQuoteExpiry(body.quoteExpiresAt) || body.quoteExpiresAt && body.status !== "quoted") throw new ServiceError(400);
        const r = await api.POST("/operator/logistics/parcels/{id}/status", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseParcel(r.data);
        if (receipt.id !== id || (receipt.quoteExpiresAt ? Date.parse(receipt.quoteExpiresAt) : null) !==
          (body.quoteExpiresAt ? Date.parse(body.quoteExpiresAt) : null)) throw new ServiceError(503);
        return receipt;
      }),
    captainParcels: (s: Session) =>
      bounded(async (signal): Promise<CaptainParcel[]> => {
        const r = await api.GET("/captain/parcels", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseCaptainParcel);
      }),
    transitionCaptainParcel: (s: Session, id: number, body: TransitionCaptainParcelInput) =>
      bounded(async (signal): Promise<ParcelRequest> => {
        if (!storeId(id) || !storeId(body.revision) || !captainActions.has(body.action)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/captain/parcels/{id}/transition", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseParcel(r.data);
        if (receipt.id !== id) throw new ServiceError(503);
        return receipt;
      }),
    reportCaptainParcelException: (s: Session, id: number, body: ReportCaptainParcelExceptionInput) =>
      bounded(async (signal): Promise<ParcelRequest> => {
        if (!storeId(id) || !storeId(body.revision) || !exceptionReasons.has(body.reason as ParcelExceptionReason)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/captain/parcels/{id}/exception", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseParcel(r.data);
        if (receipt.id !== id || receipt.status !== "exception" || receipt.revision !== body.revision + 1) {
          throw new ServiceError(503);
        }
        return receipt;
      }),
    resolveOperatorParcelException: (s: Session, id: number, body: ResolveOperatorParcelExceptionInput) =>
      bounded(async (signal): Promise<ParcelRequest> => {
        if (!storeId(id) || !storeId(body.revision) || (body.status !== "returned" && body.status !== "cancelled")) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/parcels/{id}/exception/resolve", {
          signal,
          headers: headers(s),
          params: { path: { id } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseParcel(r.data);
        if (receipt.id !== id || receipt.status !== body.status || receipt.revision !== body.revision + 1) {
          throw new ServiceError(503);
        }
        return receipt;
      }),
  };
}
