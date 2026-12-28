import type { ClientContext } from "../../client-context";
import type {
  CaptainMaintenanceReminder,
  RecordVehicleFuelInput,
  SubmitVehicleInspectionInput,
  UpdateCaptainMaintenanceReminderInput,
  VehicleFuelReport,
  VehicleInspectionReport,
} from "./contracts";
import type { Session } from "../identity/contracts";
import { ServiceError } from "../../service-error";
import { isIsoDate as validFleetDate, isNonNilUuid, record, storeId, validDraftText } from "../../validation/primitives";

const vehicleTypes = new Set(["bicycle", "motorcycle", "car", "van"]);
const fleetFuelTypes = new Set(["petrol", "diesel", "other"]);
const fleetInspectionFindings = new Set(["none", "reported"]);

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
    storeId(value.vehicleId) &&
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
    !storeId(value.vehicleId) ||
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
          row.vehicleId !== body.vehicleId ||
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
          !storeId(body.vehicleId) ||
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
          report.vehicleId !== body.vehicleId ||
          report.vehicleRevision !== body.vehicleRevision ||
          report.findings !== body.findings ||
          report.notes !== notes
        )
          throw new ServiceError(503);
        return report;
      }),
  };
}
