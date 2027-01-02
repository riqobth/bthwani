import assert from "node:assert/strict";
import test from "node:test";
import { validPendingEmployeeCreate } from "./employee-create-state.ts";

const scope = "a".repeat(64);
const pending = {
  scope, storeId: 5,
  body: {
    commandId: "00000000-0000-4000-8000-000000000001",
    fullName: "أحمد", jobTitle: "محاسب", department: "", phone: "",
    startDate: "2026-01-01", employmentStatus: "active", notes: "", documents: [],
  },
};

test("a saved creation belongs to its account and store", () => {
  assert.equal(validPendingEmployeeCreate(pending, scope, 5), true);
  assert.equal(validPendingEmployeeCreate(pending, "b".repeat(64), 5), false);
  assert.equal(validPendingEmployeeCreate(pending, scope, 6), false);
});

test("invalid or non-creation payloads cannot be replayed", () => {
  for (const body of [null, {}, { ...pending.body, commandId: "" },
    { ...pending.body, expectedRevision: "1" }, { ...pending.body, startDate: "tomorrow" }]) {
    assert.equal(validPendingEmployeeCreate({ ...pending, body }, scope, 5), false);
  }
});
