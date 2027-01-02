import type { components } from "../../generated/api.generated";

export type WorkforceDocumentRef =
  components["schemas"]["WorkforceDocumentRef"];
export type WorkforceDocumentKind = WorkforceDocumentRef["kind"];
export type WorkforceShift = components["schemas"]["WorkforceShift"];
export type WorkforceEmployee = components["schemas"]["WorkforceEmployee"];
export type WorkforceEmploymentStatus = WorkforceEmployee["employmentStatus"];
export type WorkforceEmployeePage =
  components["schemas"]["WorkforceEmployeePage"];
export type WorkforceSaveEmployeeRequest =
  components["schemas"]["WorkforceSaveEmployeeRequest"];
export type WorkforceEndEmployeeRequest =
  components["schemas"]["WorkforceEndEmployeeRequest"];
export type WorkforceSaveShiftRequest =
  components["schemas"]["WorkforceSaveShiftRequest"];
export type WorkforceDeleteShiftRequest =
  components["schemas"]["WorkforceDeleteShiftRequest"];
export type WorkforceDeleteShiftResult =
  components["schemas"]["WorkforceDeleteShiftResult"];
