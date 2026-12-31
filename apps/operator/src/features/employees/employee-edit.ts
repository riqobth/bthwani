import type {
  WorkforceDocumentKind,
  WorkforceEmployee,
  WorkforceSaveEmployeeRequest,
} from "@bthwani/api-client";

export interface CompanyEmployeeFields {
  fullName: string;
  jobTitle: string;
  department?: string;
  phone?: string;
  employmentStatus?: "active" | "on_leave";
  startDate: string;
  notes?: string;
  docTitle?: string;
  docKind?: WorkforceDocumentKind;
  docRef?: string;
}

type EmployeeVersion = Pick<WorkforceEmployee, "id" | "revision" | "documents">;
type Command = { signature: string; commandId: string };

export function companyEmployeeRequest(
  fields: CompanyEmployeeFields,
  employee: EmployeeVersion | null,
  commandId: string,
): WorkforceSaveEmployeeRequest {
  const documents = [...(employee?.documents ?? [])];
  if (fields.docTitle?.trim()) {
    documents[0] = {
      ...documents[0],
      title: fields.docTitle.trim(),
      kind: fields.docKind ?? "id_card",
      refCode: fields.docRef?.trim() ?? "",
    };
  }
  return {
    commandId,
    expectedRevision: employee?.revision,
    fullName: fields.fullName.trim(),
    jobTitle: fields.jobTitle.trim(),
    department: fields.department?.trim() ?? "",
    phone: fields.phone?.trim() ?? "",
    employmentStatus: fields.employmentStatus ?? "active",
    startDate: fields.startDate.trim(),
    notes: fields.notes ?? "",
    documents,
  };
}

export function employeeCommand(
  previous: Command | null,
  fields: CompanyEmployeeFields,
  employee: Pick<EmployeeVersion, "id" | "revision"> | null,
  newId: () => string,
): Command {
  const signature = JSON.stringify([employee?.id, employee?.revision, fields]);
  return previous?.signature === signature ? previous : { signature, commandId: newId() };
}
