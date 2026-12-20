import type { ClientContext } from "../client-context";
import type { Session, SubmitVehicleInspectionInput, VehicleInspectionReport } from "../contracts";
import { ServiceError } from "../service-error";
import { isNonNilUuid, record, storeId, validDraftText } from "../validation/primitives";

const types = new Set(["bicycle", "motorcycle", "car", "van"]);
const findings = new Set(["none", "reported"]);

function parseReport(value: unknown): VehicleInspectionReport {
  if (!record(value) || !storeId(value.id) || !storeId(value.captainPersonId) ||
      !storeId(value.vehicleRevision) || !isNonNilUuid(value.requestId) ||
      typeof value.vehicleType !== "string" || !types.has(value.vehicleType) ||
      typeof value.plateNumber !== "string" || !value.plateNumber || value.plateNumber.length > 32 ||
      typeof value.makeModel !== "string" || !value.makeModel || value.makeModel.length > 80 ||
      typeof value.findings !== "string" || !findings.has(value.findings) ||
      typeof value.notes !== "string" || Array.from(value.notes).length > 500 || !validDraftText(value.notes) ||
      (value.findings === "reported" && !value.notes.trim()) ||
      typeof value.reportedAt !== "string" || !Number.isFinite(Date.parse(value.reportedAt))) {
    throw new ServiceError(503);
  }
  return value as VehicleInspectionReport;
}

function parseReports(value: unknown): VehicleInspectionReport[] {
  if (!Array.isArray(value)) throw new ServiceError(503);
  const reports = value.map(parseReport);
  if (new Set(reports.map(r => r.id)).size !== reports.length) throw new ServiceError(503);
  return reports;
}

export function vehicleInspectionOperations({ api, headers, bounded }: ClientContext) {
  return {
    captainVehicleInspections: (s: Session, before?: number) => bounded(async signal => {
      if (before !== undefined && !storeId(before)) throw new ServiceError(400);
      const r = await api.GET("/captain/vehicle/inspections", { signal, headers: headers(s), params: { query: { before } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const reports = parseReports(r.data);
      if (reports.length > 50 || reports.some(report => report.id === before)) throw new ServiceError(503);
      return reports;
    }),
    operatorVehicleInspections: (s: Session, before?: number) => bounded(async signal => {
      if (before !== undefined && !storeId(before)) throw new ServiceError(400);
      const r = await api.GET("/operator/fleet/vehicle-inspections", { signal, headers: headers(s), params: { query: { before } } });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const reports = parseReports(r.data);
      if (reports.length > 100 || reports.some(report => report.id === before)) throw new ServiceError(503);
      return reports;
    }),
    submitVehicleInspection: (s: Session, body: SubmitVehicleInspectionInput) => bounded(async signal => {
      const notes = body.notes.trim();
      if (!isNonNilUuid(body.requestId) || !storeId(body.vehicleRevision) || !findings.has(body.findings) ||
          Array.from(notes).length > 500 || !validDraftText(notes) || (body.findings === "reported" && !notes)) {
        throw new ServiceError(400);
      }
      const r = await api.POST("/captain/vehicle/inspections", {
        signal, headers: headers(s), body: { ...body, notes },
      });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const report = parseReport(r.data);
      if (report.requestId.toLowerCase() !== body.requestId.toLowerCase() ||
          report.vehicleRevision !== body.vehicleRevision || report.findings !== body.findings || report.notes !== notes) {
        throw new ServiceError(503);
      }
      return report;
    }),
  };
}
