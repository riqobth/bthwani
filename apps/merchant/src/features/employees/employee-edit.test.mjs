import assert from "node:assert/strict";
import test from "node:test";
import { employeeEditRequest } from "./employee-edit.ts";

test("editing retains document references and the original revision", () => {
  const employee = {
    revision: "7",
    documents: [{ title: "عقد", kind: "contract", refCode: "C-1" }],
  };
  const fields = {
    fullName: " أحمد ",
    jobTitle: " محاسب ",
    department: " المالية ",
    phone: "",
    startDate: "2026-01-01",
    employmentStatus: "on_leave",
    notes: "ملاحظة",
  };
  const request = employeeEditRequest(employee, fields, "request-1");
  assert.equal(request.expectedRevision, "7");
  assert.equal(request.commandId, "request-1");
  assert.equal(request.fullName, "أحمد");
  assert.equal(request.employmentStatus, "on_leave");
  assert.deepEqual(request.documents, employee.documents);
});
