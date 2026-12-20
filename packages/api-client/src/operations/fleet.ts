import type { ClientContext } from "../client-context";
import type {
  CaptainVehicle,
  CaptainVehicleDocument,
  OperatorCaptainVehicle,
  OperatorVehicleDocumentContext,
  ReviewCaptainVehicleDocumentInput,
  ReviewCaptainVehicleInput,
  Session,
  UpsertCaptainVehicleDocumentInput,
  UpsertCaptainVehicleInput,
} from "../contracts";
import { ServiceError } from "../service-error";
import { storeId } from "../validation/primitives";

const vehicleTypes = new Set(["bicycle", "motorcycle", "car", "van"]);
const docTypes = new Set(["driver_license", "vehicle_registration", "insurance"]);
const states = new Set(["pending", "verified", "rejected"]);
const datePattern = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;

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

function parseVehicleDocument(value: unknown): CaptainVehicleDocument {
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw new ServiceError(503);
  const r = value as Record<string, unknown>;
  const expiresOk =
    r.expiresOn === undefined ||
    r.expiresOn === null ||
    (typeof r.expiresOn === "string" && datePattern.test(r.expiresOn));
  if (
    !storeId(r.captainPersonId) ||
    !storeId(r.revision) ||
    typeof r.docType !== "string" ||
    !docTypes.has(r.docType) ||
    typeof r.documentNumber !== "string" ||
    r.documentNumber.length < 1 ||
    r.documentNumber.length > 64 ||
    !expiresOk ||
    typeof r.verificationState !== "string" ||
    !states.has(r.verificationState) ||
    typeof r.reviewNote !== "string" ||
    typeof r.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as CaptainVehicleDocument;
}

function parseVehicleDocumentContext(value: unknown): OperatorVehicleDocumentContext {
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw new ServiceError(503);
  const r = value as Record<string, unknown>;
  if (typeof r.vehicle !== "object" || r.vehicle === null || Array.isArray(r.vehicle)) throw new ServiceError(503);
  const v = r.vehicle as Record<string, unknown>;
  if (
    !storeId(v.revision) ||
    typeof v.vehicleType !== "string" || !vehicleTypes.has(v.vehicleType) ||
    typeof v.plateNumber !== "string" || v.plateNumber.length < 1 || v.plateNumber.length > 32 ||
    typeof v.makeModel !== "string" || v.makeModel.length < 1 || v.makeModel.length > 80
  ) throw new ServiceError(503);
  return { document: parseVehicleDocument(r.document), vehicle: v as OperatorVehicleDocumentContext["vehicle"] };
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
    captainVehicleDocuments: (s: Session) =>
      bounded(async (signal): Promise<CaptainVehicleDocument[]> => {
        const r = await api.GET("/captain/vehicle/documents", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseVehicleDocument);
      }),
    upsertCaptainVehicleDocument: (s: Session, body: UpsertCaptainVehicleDocumentInput) =>
      bounded(async (signal): Promise<CaptainVehicleDocument> => {
        if (
          !docTypes.has(body.docType) ||
          !body.documentNumber.trim() ||
          !Number.isSafeInteger(body.revision) ||
          body.revision < 0 ||
          (body.expiresOn != null && body.expiresOn !== "" && !datePattern.test(body.expiresOn))
        ) {
          throw new ServiceError(400);
        }
        const r = await api.PUT("/captain/vehicle/documents", {
          signal,
          headers: headers(s),
          body: { ...body, documentNumber: body.documentNumber.trim() },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseVehicleDocument(r.data);
      }),
    operatorVehicleDocuments: (s: Session) =>
      bounded(async (signal): Promise<CaptainVehicleDocument[]> => {
        const r = await api.GET("/operator/fleet/vehicles/documents", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseVehicleDocument);
      }),
    operatorVehicleDocumentContexts: (s: Session) =>
      bounded(async (signal): Promise<OperatorVehicleDocumentContext[]> => {
        const r = await api.GET("/operator/fleet/vehicles/document-reviews", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseVehicleDocumentContext);
      }),
    reviewOperatorVehicleDocument: (s: Session, personId: number, body: ReviewCaptainVehicleDocumentInput) =>
      bounded(async (signal): Promise<CaptainVehicleDocument> => {
        if (
          !storeId(personId) ||
          !docTypes.has(body.docType) ||
          !storeId(body.revision) ||
          (body.state !== "verified" && body.state !== "rejected") ||
          (body.state === "rejected" && !(body.note ?? "").trim())
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/fleet/vehicles/{personId}/documents/review", {
          signal,
          headers: headers(s),
          params: { path: { personId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseVehicleDocument(r.data);
      }),
  };
}
