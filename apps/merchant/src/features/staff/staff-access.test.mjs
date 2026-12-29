import { test } from "node:test";
import assert from "node:assert/strict";
import { readWorkspaceAccess } from "./workspace-access.ts";
import { validStaffCommand } from "./staff-command-validation.ts";

test("workspace access preserves explicit role and rejects ambiguous identities", () => {
  const rows = [
    { storeId: 1, name: "Owner", access: "owner" },
    { storeId: 2, name: "Staff", access: "manager" },
  ];
  const result = readWorkspaceAccess(rows);
  assert.equal(result.access.get(1), "owner");
  assert.equal(result.access.get(2), "manager");
  assert.deepEqual(result.stores, [
    { id: 1, name: "Owner" },
    { id: 2, name: "Staff" },
  ]);
  assert.throws(() =>
    readWorkspaceAccess([
      ...rows,
      { storeId: 2, name: "Other", access: "owner" },
    ]),
  );
  assert.throws(() =>
    readWorkspaceAccess([{ storeId: 3, name: "Other", access: "admin" }]),
  );
});

test("persisted staff commands reject malformed scope and out-of-range durations", () => {
  const id = "00000000-0000-4000-8000-000000000001";
  const invite = {
    kind: "invite",
    requestId: id,
    role: "manager",
    invitationSeconds: 60,
    accessSeconds: 3600,
  };
  assert.equal(validStaffCommand(invite), true);
  for (const invalid of [
    { ...invite, role: ["manager"] },
    { ...invite, accessSeconds: 59 },
    { ...invite, invitationSeconds: 2592001 },
    { ...invite, extra: true },
  ]) {
    assert.equal(validStaffCommand(invalid), false);
  }
  assert.equal(
    validStaffCommand({
      kind: "claim",
      requestId: id,
      expectedRevision: 1,
      accept: true,
    }),
    true,
  );
  assert.equal(
    validStaffCommand({
      kind: "claim",
      requestId: id,
      expectedRevision: 0,
      accept: true,
    }),
    false,
  );
});

import {
  validStaffCatalogCommand,
  observedCatalogOutcome,
} from "./staff-catalog-command.ts";
test("catalog recovery compares revisions and exact requested values", () => {
  const input = {
    revision: "2",
    priceMinor: 250,
    currency: "YER",
    available: false,
  };
  assert.equal(
    observedCatalogOutcome({ ...input, revision: "2" }, input),
    "unchanged",
  );
  assert.equal(
    observedCatalogOutcome({ ...input, revision: "3" }, input),
    "matches",
  );
  assert.equal(
    observedCatalogOutcome({ ...input, revision: "4", priceMinor: 300 }, input),
    "changed",
  );
  const command = { requestId: "00000000-0000-4000-8000-000000000001", input };
  assert.equal(validStaffCatalogCommand(command), true);
  assert.equal(
    validStaffCatalogCommand({
      ...command,
      input: { ...input, revision: "0" },
    }),
    false,
  );
  assert.equal(
    validStaffCatalogCommand({
      ...command,
      input: { ...input, priceMinor: -1 },
    }),
    false,
  );
});

import {
  validStaffOrderCommand,
  observedOrderOutcome,
} from "./staff-order-command.ts";

test("order recovery validates intent and only recognizes the requested transition", () => {
  const command = {
    requestId: "00000000-0000-4000-8000-000000000001",
    action: "accept",
    revision: "12",
  };
  assert.equal(validStaffOrderCommand(command), true);
  for (const invalid of [
    { ...command, action: "authorize" },
    { ...command, revision: "0" },
    { ...command, revision: "12.5" },
    { ...command, requestId: "missing" },
    { ...command, extra: true },
  ])
    assert.equal(validStaffOrderCommand(invalid), false);
  for (const [action, status] of [
    ["accept", "accepted"],
    ["reject", "rejected"],
    ["mark_ready", "ready"],
    ["complete", "completed"],
  ]) {
    assert.equal(observedOrderOutcome(status, action), true);
    assert.equal(observedOrderOutcome("pending", action), false);
  }
});

import { validStaffInvitationToken } from "./staff-invitation-token.ts";
test("invitation secrets are validated and never persisted in command slots", () => {
  const token = "A".repeat(43);
  assert.equal(validStaffInvitationToken(token), true);
  for (const invalid of ["", token + "=", "A".repeat(42), " ".repeat(43), null])
    assert.equal(validStaffInvitationToken(invalid), false);
  const command = {
    kind: "claim",
    requestId: "00000000-0000-4000-8000-000000000001",
    expectedRevision: 1,
    accept: true,
  };
  assert.equal(validStaffCommand(command), true);
  assert.equal(validStaffCommand({ ...command, token }), false);
});
