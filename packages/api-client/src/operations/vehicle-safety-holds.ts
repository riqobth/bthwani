import type { ClientContext } from "../client-context";
import type {
  PlaceVehicleSafetyHoldInput,
  ReleaseVehicleSafetyHoldInput,
  Session,
  VehicleSafetyHold,
} from "../contracts";
import { ServiceError } from "../service-error";
import { isNonNilUuid, record, storeId, validDraftText } from "../validation/primitives";

const vehicleTypes = new Set(["bicycle", "motorcycle", "car", "van"]);

function validText(value: unknown): value is string {
  return (
    typeof value === "string" &&
    value.trim().length > 0 &&
    Array.from(value).length <= 500 &&
    validDraftText(value)
  );
}

function parseHold(value: unknown): VehicleSafetyHold {
  if (
    !record(value) ||
    !storeId(value.id) ||
    !storeId(value.captainPersonId) ||
    typeof value.active !== "boolean" ||
    !isNonNilUuid(value.placeRequestId) ||
    !storeId(value.placedByOperatorId) ||
    !storeId(value.placedVehicleRevision) ||
    typeof value.vehicleType !== "string" ||
    !vehicleTypes.has(value.vehicleType) ||
    typeof value.plateNumber !== "string" ||
    !value.plateNumber ||
    value.plateNumber.length > 32 ||
    typeof value.makeModel !== "string" ||
    !value.makeModel ||
    value.makeModel.length > 80 ||
    !validText(value.reason) ||
    !validText(value.returnConditions) ||
    typeof value.placedAt !== "string" ||
    !Number.isFinite(Date.parse(value.placedAt))
  ) {
    throw new ServiceError(503);
  }
  if (!value.active) {
    if (
      !isNonNilUuid(value.releaseRequestId) ||
      !storeId(value.releasedByOperatorId) ||
      !storeId(value.releasedVehicleRevision) ||
      !validText(value.releaseNote) ||
      typeof value.releasedAt !== "string" ||
      !Number.isFinite(Date.parse(value.releasedAt))
    ) {
      throw new ServiceError(503);
    }
  }
  return value as VehicleSafetyHold;
}

function parseHolds(value: unknown): VehicleSafetyHold[] {
  if (!Array.isArray(value)) throw new ServiceError(503);
  const holds = value.map(parseHold);
  if (new Set(holds.map((h) => h.id)).size !== holds.length) throw new ServiceError(503);
  return holds;
}

export function vehicleSafetyHoldOperations({ api, headers, bounded }: ClientContext) {
  return {
    captainVehicleSafetyHolds: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/captain/vehicle/safety-holds", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const holds = parseHolds(r.data);
        if (holds.length > 100) throw new ServiceError(503);
        return holds;
      }),
    operatorVehicleSafetyHolds: (s: Session, captainPersonId?: number) =>
      bounded(async (signal) => {
        if (captainPersonId !== undefined && !storeId(captainPersonId)) throw new ServiceError(400);
        const r = await api.GET("/operator/fleet/vehicle-safety-holds", {
          signal,
          headers: headers(s),
          params: { query: { captainPersonId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const holds = parseHolds(r.data);
        if (holds.length > 100) throw new ServiceError(503);
        return holds;
      }),
    placeOperatorVehicleSafetyHold: (
      s: Session,
      personId: number,
      body: PlaceVehicleSafetyHoldInput,
    ) =>
      bounded(async (signal) => {
        const reason = body.reason.trim();
        const returnConditions = body.returnConditions.trim();
        if (
          !storeId(personId) ||
          !isNonNilUuid(body.requestId) ||
          !storeId(body.vehicleRevision) ||
          !validText(reason) ||
          !validText(returnConditions)
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/fleet/vehicles/{personId}/safety-holds", {
          signal,
          headers: headers(s),
          params: { path: { personId } },
          body: { ...body, reason, returnConditions },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseHold(r.data);
      }),
    releaseOperatorVehicleSafetyHold: (
      s: Session,
      holdId: number,
      body: ReleaseVehicleSafetyHoldInput,
    ) =>
      bounded(async (signal) => {
        const releaseNote = body.releaseNote.trim();
        if (
          !storeId(holdId) ||
          !isNonNilUuid(body.requestId) ||
          !storeId(body.vehicleRevision) ||
          !validText(releaseNote)
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/fleet/vehicle-safety-holds/{holdId}/release", {
          signal,
          headers: headers(s),
          params: { path: { holdId } },
          body: { ...body, releaseNote },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseHold(r.data);
      }),
  };
}
