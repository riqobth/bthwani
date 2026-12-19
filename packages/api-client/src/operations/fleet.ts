import type { ClientContext } from "../client-context";
import type {
  CaptainVehicle,
  OperatorCaptainVehicle,
  ReviewCaptainVehicleInput,
  Session,
  UpsertCaptainVehicleInput,
} from "../contracts";
import { ServiceError } from "../service-error";
import { storeId } from "../validation/primitives";

const vehicleTypes = new Set(["bicycle", "motorcycle", "car", "van"]);
const states = new Set(["pending", "verified", "rejected"]);

function validVehicleBase(value: unknown): value is CaptainVehicle {
  if (typeof value !== "object" || value === null || Array.isArray(value)) return false;
  const r = value as Record<string, unknown>;
  return (
    storeId(r.captainPersonId) &&
    storeId(r.revision) &&
    typeof r.vehicleType === "string" &&
    vehicleTypes.has(r.vehicleType) &&
    typeof r.plateNumber === "string" &&
    r.plateNumber.length >= 1 &&
    r.plateNumber.length <= 32 &&
    typeof r.makeModel === "string" &&
    r.makeModel.length >= 1 &&
    r.makeModel.length <= 80 &&
    typeof r.color === "string" &&
    r.color.length >= 1 &&
    r.color.length <= 40 &&
    typeof r.verificationState === "string" &&
    states.has(r.verificationState) &&
    typeof r.reviewNote === "string" &&
    typeof r.updatedAt === "string"
  );
}

function parseVehicle(value: unknown): CaptainVehicle {
  if (!validVehicleBase(value)) throw new ServiceError(503);
  return value;
}

function parseOperatorVehicle(value: unknown): OperatorCaptainVehicle {
  if (!validVehicleBase(value)) throw new ServiceError(503);
  const r = value as unknown as Record<string, unknown>;
  if (typeof r.captainActive !== "boolean") throw new ServiceError(503);
  return value as OperatorCaptainVehicle;
}

export function fleetOperations(context: ClientContext) {
  const { api, headers, bounded } = context;
  return {
    captainVehicle: (s: Session) =>
      bounded(async (signal): Promise<CaptainVehicle | null> => {
        const r = await api.GET("/captain/vehicle", { signal, headers: headers(s) });
        if (r.response.status === 404) return null;
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseVehicle(r.data);
      }),
    upsertCaptainVehicle: (s: Session, body: UpsertCaptainVehicleInput) =>
      bounded(async (signal): Promise<CaptainVehicle> => {
        if (!vehicleTypes.has(body.vehicleType) || !Number.isSafeInteger(body.revision) || body.revision < 0) {
          throw new ServiceError(400);
        }
        const r = await api.PUT("/captain/vehicle", { signal, headers: headers(s), body });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseVehicle(r.data);
      }),
    operatorVehicles: (s: Session) =>
      bounded(async (signal): Promise<OperatorCaptainVehicle[]> => {
        const r = await api.GET("/operator/fleet/vehicles", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseOperatorVehicle);
      }),
    reviewOperatorVehicle: (s: Session, personId: number, body: ReviewCaptainVehicleInput) =>
      bounded(async (signal): Promise<OperatorCaptainVehicle> => {
        if (!storeId(personId) || !storeId(body.revision) || (body.state !== "verified" && body.state !== "rejected")) {
          throw new ServiceError(400);
        }
        if (body.state === "rejected" && !body.note.trim()) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/fleet/vehicles/{personId}/review", {
          signal,
          headers: headers(s),
          params: { path: { personId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseOperatorVehicle(r.data);
      }),
  };
}
