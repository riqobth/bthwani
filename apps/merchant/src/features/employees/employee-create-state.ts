import type { WorkforceSaveEmployeeRequest } from "@bthwani/api-client";

export type PendingEmployeeCreate = {
  scope: string;
  storeId: number;
  body: WorkforceSaveEmployeeRequest;
};

export function validPendingEmployeeCreate(value: unknown, scope: string, storeId: number): value is PendingEmployeeCreate {
  if (!value || typeof value !== "object") return false;
  const item = value as PendingEmployeeCreate;
  const body = item.body;
  return item.scope === scope && item.storeId === storeId && !!body &&
    typeof body.commandId === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(body.commandId) &&
    typeof body.fullName === "string" && body.fullName.length > 0 && body.fullName.length <= 120 &&
    typeof body.jobTitle === "string" && body.jobTitle.length > 0 && body.jobTitle.length <= 120 &&
    typeof body.department === "string" && body.department.length <= 100 &&
    typeof body.phone === "string" && body.phone.length <= 32 &&
    typeof body.startDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(body.startDate) &&
    body.employmentStatus === "active" && body.notes === "" &&
    Array.isArray(body.documents) && body.documents.length === 0 && body.expectedRevision === undefined;
}
