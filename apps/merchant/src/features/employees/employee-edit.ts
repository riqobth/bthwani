import type {
  WorkforceEmployee,
  WorkforceSaveEmployeeRequest,
} from "@bthwani/api-client";

export type EmployeeEditFields = Pick<
  WorkforceEmployee,
  "fullName" | "jobTitle" | "department" | "phone" | "startDate" | "notes"
> & { employmentStatus: "active" | "on_leave" };

export function employeeEditRequest(
  employee: WorkforceEmployee,
  fields: EmployeeEditFields,
  commandId: string,
): WorkforceSaveEmployeeRequest {
  return {
    commandId,
    expectedRevision: employee.revision,
    fullName: fields.fullName.trim(),
    jobTitle: fields.jobTitle.trim(),
    department: fields.department.trim(),
    phone: fields.phone.trim(),
    startDate: fields.startDate.trim(),
    employmentStatus: fields.employmentStatus,
    notes: fields.notes,
    documents: employee.documents,
  };
}
