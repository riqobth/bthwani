import type { ClientContext } from "../client-context";
import type {
  CaptainMaintenanceReminder,
  CaptainVehicle,
  CaptainVehicleDocument,
  OperatorCaptainVehicle,
  OperatorVehicleDocumentContext,
  PlaceVehicleSafetyHoldInput,
  RecordVehicleFuelInput,
  ReleaseVehicleSafetyHoldInput,
  ReviewCaptainVehicleDocumentInput,
  ReviewCaptainVehicleInput,
  Session,
  SubmitVehicleInspectionInput,
  UpdateCaptainMaintenanceReminderInput,
  UpsertCaptainVehicleDocumentInput,
  UpsertCaptainVehicleInput,
  VehicleFuelReport,
  VehicleInspectionReport,
  VehicleSafetyHold,
} from "../contracts";
import { ServiceError } from "../service-error";
import { isNonNilUuid, record, storeId, validDraftText } from "../validation/primitives";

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

const fleetFuelTypes = new Set(["petrol", "diesel", "other"]);
const fleetInspectionFindings = new Set(["none", "reported"]);

function validFleetDate(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value) || value < "1900-01-01" || value > "2090-12-31")
    return false;
  const date = new Date(`${value}T00:00:00Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

function validFleetNote(value: unknown): value is string {
  return (
    typeof value === "string" &&
    value.trim().length > 0 &&
    Array.from(value).length <= 500 &&
    validDraftText(value)
  );
}

function validReminderRevision(v: unknown): v is number {
  return typeof v === "number" && Number.isSafeInteger(v) && v >= 0 && v < Number.MAX_SAFE_INTEGER;
}

function parseMaintenanceReminder(v: unknown): CaptainMaintenanceReminder {
  if (
    !record(v) ||
    !storeId(v.captainPersonId) ||
    !validReminderRevision(v.revision) ||
    (v.nextDue !== null && !validFleetDate(v.nextDue)) ||
    (v.revision === 0 && v.nextDue !== null)
  )
    throw new ServiceError(503);
  return v as CaptainMaintenanceReminder;
}

function validFuelValues(value: Record<string, unknown>) {
  return (
    storeId(value.captainPersonId) &&
    storeId(value.vehicleRevision) &&
    typeof value.fuelType === "string" &&
    fleetFuelTypes.has(value.fuelType) &&
    typeof value.volumeMl === "number" &&
    Number.isSafeInteger(value.volumeMl) &&
    value.volumeMl >= 1 &&
    value.volumeMl <= 1000000000 &&
    typeof value.odometerKm === "number" &&
    Number.isSafeInteger(value.odometerKm) &&
    value.odometerKm >= 0 &&
    value.odometerKm <= 10000000 &&
    validFleetDate(value.fueledOn) &&
    typeof value.reference === "string" &&
    !!value.reference.trim() &&
    Array.from(value.reference).length <= 120 &&
    validDraftText(value.reference)
  );
}

function parseFuelReport(value: unknown): VehicleFuelReport {
  if (
    !record(value) ||
    !validFuelValues(value) ||
    !storeId(value.id) ||
    !storeId(value.operatorPersonId) ||
    !isNonNilUuid(value.requestId) ||
    typeof value.vehicleType !== "string" ||
    !vehicleTypes.has(value.vehicleType) ||
    typeof value.plateNumber !== "string" ||
    !value.plateNumber ||
    value.plateNumber.length > 32 ||
    typeof value.makeModel !== "string" ||
    !value.makeModel ||
    value.makeModel.length > 80 ||
    typeof value.recordedAt !== "string" ||
    !Number.isFinite(Date.parse(value.recordedAt))
  )
    throw new ServiceError(503);
  return value as VehicleFuelReport;
}

function parseInspectionReport(value: unknown): VehicleInspectionReport {
  if (
    !record(value) ||
    !storeId(value.id) ||
    !storeId(value.captainPersonId) ||
    !storeId(value.vehicleRevision) ||
    !isNonNilUuid(value.requestId) ||
    typeof value.vehicleType !== "string" ||
    !vehicleTypes.has(value.vehicleType) ||
    typeof value.plateNumber !== "string" ||
    !value.plateNumber ||
    value.plateNumber.length > 32 ||
    typeof value.makeModel !== "string" ||
    !value.makeModel ||
    value.makeModel.length > 80 ||
    typeof value.findings !== "string" ||
    !fleetInspectionFindings.has(value.findings) ||
    typeof value.notes !== "string" ||
    Array.from(value.notes).length > 500 ||
    !validDraftText(value.notes) ||
    (value.findings === "reported" && !value.notes.trim()) ||
    typeof value.reportedAt !== "string" ||
    !Number.isFinite(Date.parse(value.reportedAt))
  )
    throw new ServiceError(503);
  return value as VehicleInspectionReport;
}

function parseInspectionReports(value: unknown): VehicleInspectionReport[] {
  if (!Array.isArray(value)) throw new ServiceError(503);
  const reports = value.map(parseInspectionReport);
  if (new Set(reports.map((r) => r.id)).size !== reports.length) throw new ServiceError(503);
  return reports;
}

function parseSafetyHold(value: unknown): VehicleSafetyHold {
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
    !validFleetNote(value.reason) ||
    !validFleetNote(value.returnConditions) ||
    typeof value.placedAt !== "string" ||
    !Number.isFinite(Date.parse(value.placedAt))
  )
    throw new ServiceError(503);
  if (!value.active) {
    if (
      !isNonNilUuid(value.releaseRequestId) ||
      !storeId(value.releasedByOperatorId) ||
      !storeId(value.releasedVehicleRevision) ||
      !validFleetNote(value.releaseNote) ||
      typeof value.releasedAt !== "string" ||
      !Number.isFinite(Date.parse(value.releasedAt))
    )
      throw new ServiceError(503);
  }
  return value as VehicleSafetyHold;
}

function parseSafetyHolds(value: unknown): VehicleSafetyHold[] {
  if (!Array.isArray(value)) throw new ServiceError(503);
  const holds = value.map(parseSafetyHold);
  if (new Set(holds.map((h) => h.id)).size !== holds.length) throw new ServiceError(503);
  return holds;
}

export function fleetComplianceOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    captainMaintenanceReminder: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/captain/maintenance-reminder", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseMaintenanceReminder(r.data);
      }),
    updateCaptainMaintenanceReminder: (s: Session, body: UpdateCaptainMaintenanceReminderInput) =>
      bounded(async (signal) => {
        if (!validReminderRevision(body.revision) || (body.nextDue !== null && !validFleetDate(body.nextDue)))
          throw new ServiceError(400);
        const r = await api.PUT("/captain/maintenance-reminder", { signal, headers: writeHeaders(s), body });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseMaintenanceReminder(r.data);
        if (out.nextDue !== body.nextDue || (out.revision !== body.revision && out.revision !== body.revision + 1))
          throw new ServiceError(503);
        return out;
      }),
    operatorVehicleFuelReports: (session: Session, before?: number) =>
      bounded(async (signal) => {
        if (before !== undefined && !storeId(before)) throw new ServiceError(400);
        const r = await api.GET("/operator/fleet/vehicle-fuel-reports", {
          signal,
          headers: headers(session),
          params: { query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data) || r.data.length > 100) throw new ServiceError(503);
        const rows = r.data.map(parseFuelReport);
        let cursor = before;
        for (const row of rows) {
          if (cursor !== undefined && row.id >= cursor) throw new ServiceError(503);
          cursor = row.id;
        }
        return rows;
      }),
    recordVehicleFuel: (session: Session, body: RecordVehicleFuelInput) =>
      bounded(async (signal) => {
        if (!record(body) || typeof body.reference !== "string") throw new ServiceError(400);
        const reference = body.reference.trim();
        if (!isNonNilUuid(body.requestId) || !validFuelValues({ ...body, reference })) throw new ServiceError(400);
        const r = await api.POST("/operator/fleet/vehicle-fuel-reports", {
          signal,
          headers: headers(session),
          body: { ...body, reference },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const row = parseFuelReport(r.data);
        if (
          row.requestId.toLowerCase() !== body.requestId.toLowerCase() ||
          row.captainPersonId !== body.captainPersonId ||
          row.vehicleRevision !== body.vehicleRevision ||
          row.fuelType !== body.fuelType ||
          row.volumeMl !== body.volumeMl ||
          row.odometerKm !== body.odometerKm ||
          row.fueledOn !== body.fueledOn ||
          row.reference !== reference
        )
          throw new ServiceError(503);
        return row;
      }),
    captainVehicleInspections: (s: Session, before?: number) =>
      bounded(async (signal) => {
        if (before !== undefined && !storeId(before)) throw new ServiceError(400);
        const r = await api.GET("/captain/vehicle/inspections", {
          signal,
          headers: headers(s),
          params: { query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const reports = parseInspectionReports(r.data);
        if (reports.length > 50 || reports.some((report) => report.id === before)) throw new ServiceError(503);
        return reports;
      }),
    operatorVehicleInspections: (s: Session, before?: number) =>
      bounded(async (signal) => {
        if (before !== undefined && !storeId(before)) throw new ServiceError(400);
        const r = await api.GET("/operator/fleet/vehicle-inspections", {
          signal,
          headers: headers(s),
          params: { query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const reports = parseInspectionReports(r.data);
        if (reports.length > 100 || reports.some((report) => report.id === before)) throw new ServiceError(503);
        return reports;
      }),
    submitVehicleInspection: (s: Session, body: SubmitVehicleInspectionInput) =>
      bounded(async (signal) => {
        const notes = body.notes.trim();
        if (
          !isNonNilUuid(body.requestId) ||
          !storeId(body.vehicleRevision) ||
          !fleetInspectionFindings.has(body.findings) ||
          Array.from(notes).length > 500 ||
          !validDraftText(notes) ||
          (body.findings === "reported" && !notes)
        )
          throw new ServiceError(400);
        const r = await api.POST("/captain/vehicle/inspections", {
          signal,
          headers: headers(s),
          body: { ...body, notes },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const report = parseInspectionReport(r.data);
        if (
          report.requestId.toLowerCase() !== body.requestId.toLowerCase() ||
          report.vehicleRevision !== body.vehicleRevision ||
          report.findings !== body.findings ||
          report.notes !== notes
        )
          throw new ServiceError(503);
        return report;
      }),
    captainVehicleSafetyHolds: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/captain/vehicle/safety-holds", { signal, headers: headers(s) });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const holds = parseSafetyHolds(r.data);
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
        const holds = parseSafetyHolds(r.data);
        if (holds.length > 100) throw new ServiceError(503);
        return holds;
      }),
    placeOperatorVehicleSafetyHold: (s: Session, personId: number, body: PlaceVehicleSafetyHoldInput) =>
      bounded(async (signal) => {
        const reason = body.reason.trim();
        const returnConditions = body.returnConditions.trim();
        if (
          !storeId(personId) ||
          !isNonNilUuid(body.requestId) ||
          !storeId(body.vehicleRevision) ||
          !validFleetNote(reason) ||
          !validFleetNote(returnConditions)
        )
          throw new ServiceError(400);
        const r = await api.POST("/operator/fleet/vehicles/{personId}/safety-holds", {
          signal,
          headers: headers(s),
          params: { path: { personId } },
          body: { ...body, reason, returnConditions },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseSafetyHold(r.data);
      }),
    releaseOperatorVehicleSafetyHold: (s: Session, holdId: number, body: ReleaseVehicleSafetyHoldInput) =>
      bounded(async (signal) => {
        const releaseNote = body.releaseNote.trim();
        if (
          !storeId(holdId) ||
          !isNonNilUuid(body.requestId) ||
          !storeId(body.vehicleRevision) ||
          !validFleetNote(releaseNote)
        )
          throw new ServiceError(400);
        const r = await api.POST("/operator/fleet/vehicle-safety-holds/{holdId}/release", {
          signal,
          headers: headers(s),
          params: { path: { holdId } },
          body: { ...body, releaseNote },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseSafetyHold(r.data);
      }),
  };
}
