const { test } = require("node:test");
const assert = require("node:assert/strict");
const { confirmFleetAccount } = require("./fleet-scoped-access.ts");

const expired = new Error("expired");
const isUnauthorized = error => error === expired;

test("a scoped denial leaves a confirmed active Operator signed in", async () => {
  assert.equal(await confirmFleetAccount(async () => ({ isOperator: true }), isUnauthorized), "active");
});

test("a revoked Operator is globally forbidden and an expired session is unauthorized", async () => {
  assert.equal(await confirmFleetAccount(async () => ({ isOperator: false }), isUnauthorized), "forbidden");
  assert.equal(await confirmFleetAccount(async () => { throw expired; }, isUnauthorized), "unauthorized");
});

test("a failed profile check does not assert account revocation", async () => {
  assert.equal(await confirmFleetAccount(async () => { throw new Error("unavailable"); }, isUnauthorized), "unconfirmed");
});
