import assert from "node:assert/strict";
import test from "node:test";
import { companyEmployeeRequest, employeeCommand } from "./employee-edit.ts";

const documents = [
  { title: "عقد", kind: "contract", refCode: "C-1" },
  { title: "رخصة", kind: "license", refCode: "L-1" },
];
const employee = { id: 4, revision: "7", documents };
const fields = {
  fullName: " أحمد ", jobTitle: " محاسب ", department: " المالية ", phone: "",
  employmentStatus: "active", startDate: "2026-01-01", notes: "",
  docTitle: " عقد محدث ", docKind: "contract", docRef: " C-2 ",
};

test("editing the first document preserves all other references", () => {
  const request = companyEmployeeRequest(fields, employee, "command-1");
  assert.equal(request.expectedRevision, "7");
  assert.equal(request.fullName, "أحمد");
  assert.deepEqual(request.documents, [
    { title: "عقد محدث", kind: "contract", refCode: "C-2" }, documents[1],
  ]);
  assert.deepEqual(employee.documents, documents);
});

test("an unchanged uncertain submission retains its command ID", () => {
  const first = employeeCommand(null, fields, employee, () => "first");
  const retry = employeeCommand(first, fields, employee, () => "second");
  assert.equal(retry.commandId, "first");
  assert.equal(employeeCommand(first, { ...fields, fullName: "أحمد", jobTitle: "محاسب" }, employee, () => "new").commandId, "first");
  assert.equal(employeeCommand(retry, { ...fields, notes: "جديد" }, employee, () => "third").commandId, "third");
  assert.equal(employeeCommand(retry, fields, { ...employee, revision: "8" }, () => "fourth").commandId, "fourth");
});
