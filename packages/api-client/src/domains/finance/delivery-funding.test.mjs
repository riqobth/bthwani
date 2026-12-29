import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, next) {
    try {
      return next(specifier, context);
    } catch (error) {
      if (specifier.startsWith(".") && !/\.[a-z]+$/i.test(specifier)) {
        return next(`${specifier}.ts`, context);
      }
      throw error;
    }
  },
});

const { deliveryFundingOperations } = await import("./delivery-funding.ts");
const { createClientContext } = await import("../../client-context.ts");
const session = { mode: "native", token: "test-token" };
const version = "00000000-0000-4000-8000-000000000001";
const request = "00000000-0000-4000-8000-000000000002";
const evidence = "00000000-0000-4000-8000-000000000003";
const row = {
  versionId: version,
  previousVersion: null,
  sponsor: "platform",
  scope: "synthetic_threshold_exemption",
  consented: true,
  activated: true,
};
const state = { storeId: 10, currency: "USD", currentVersion: version, versions: [row] };
const proposal = { requestId: request, currency: "USD", previousVersionId: version, sponsor: "store" };

function fixture(data, status = 200) {
  const calls = [];
  const context = createClientContext("https://api.example", "https://identity.example", "native");
  const call = (method) => async (path, options) => {
    calls.push({ method, path, options });
    return { data, response: { ok: status === 200, status } };
  };
  const operations = deliveryFundingOperations({
    ...context,
    api: { GET: call("GET"), POST: call("POST") },
  });
  return { operations, calls };
}

function assertCall(call, method, path, params, body) {
  assert.equal(call.method, method);
  assert.equal(call.path, path);
  assert.ok(call.options.signal instanceof AbortSignal);
  assert.deepEqual(call.options.headers, { "X-Session-Token": session.token });
  assert.deepEqual(call.options.params, params);
  assert.deepEqual(call.options.body, body);
}

test("funding reads use scoped paths, currency and session headers", async () => {
  const { operations, calls } = fixture(state);
  assert.deepEqual(await operations.operatorDeliveryFunding(session, 10, "USD"), state);
  assert.deepEqual(await operations.storeDeliveryFunding(session, 10, "USD"), state);
  const params = { path: { id: 10 }, query: { currency: "USD" } };
  assertCall(calls[0], "GET", "/operator/stores/{id}/delivery-funding", params);
  assertCall(calls[1], "GET", "/stores/{id}/delivery-funding", params);
  const empty = { ...state, currentVersion: null, versions: [] };
  assert.deepEqual(await fixture(empty).operations.storeDeliveryFunding(session, 10, "USD"), empty);
});

test("funding commands preserve request identity, path and body", async () => {
  const proposed = fixture({ versionId: request });
  assert.deepEqual(await proposed.operations.proposeDeliveryFunding(session, 10, proposal), { versionId: request });
  assertCall(proposed.calls[0], "POST", "/operator/stores/{id}/delivery-funding", { path: { id: 10 } }, proposal);
  const consent = fixture({ evidenceRef: evidence });
  assert.deepEqual(await consent.operations.consentStoreDeliveryFunding(session, 10, version), { evidenceRef: evidence });
  assertCall(consent.calls[0], "POST", "/stores/{id}/delivery-funding/{versionId}/consent", { path: { id: 10, versionId: version } });
  const activate = fixture({ evidenceRef: evidence });
  assert.deepEqual(await activate.operations.activateDeliveryFunding(session, version, { requestId: request }), { evidenceRef: evidence });
  assertCall(activate.calls[0], "POST", "/operator/delivery-funding/{versionId}/activate", { path: { versionId: version } }, { requestId: request });
});

test("funding state rejects malformed or inconsistent evidence", async () => {
  for (const data of [
    null, [], {}, { ...state, extra: true }, { ...state, storeId: 11 }, { ...state, currency: "EUR" },
    { ...state, currentVersion: "invalid" }, { ...state, versions: null },
    { ...state, versions: [row, row] },
    ...[
      { versionId: "00000000-0000-0000-0000-000000000000" },
      { previousVersion: version }, { previousVersion: "invalid" }, { sponsor: "customer" },
      { scope: "production" }, { consented: false }, { activated: null }, { extra: true },
    ].map(change => ({ ...state, versions: [{ ...row, ...change }] })),
    { ...state, versions: [{ ...row, activated: false }] },
    { ...state, versions: Array(51).fill(row) },
  ]) {
    await assert.rejects(fixture(data).operations.storeDeliveryFunding(session, 10, "USD"), { status: 503 });
  }
});

test("funding receipts require valid references and the proposed request identity", async () => {
  for (const data of [null, {}, { versionId: version }, { versionId: request, extra: true }, { versionId: "invalid" }]) {
    await assert.rejects(fixture(data).operations.proposeDeliveryFunding(session, 10, proposal), { status: 503 });
  }
  for (const data of [null, {}, { evidenceRef: "invalid" }, { evidenceRef: evidence, extra: true }]) {
    await assert.rejects(fixture(data).operations.consentStoreDeliveryFunding(session, 10, version), { status: 503 });
    await assert.rejects(fixture(data).operations.activateDeliveryFunding(session, version, { requestId: request }), { status: 503 });
  }
});

test("invalid funding commands do not reach the server", async () => {
  const { operations, calls } = fixture({});
  for (const id of [0, -1, 1.5, Number.MAX_SAFE_INTEGER + 1]) {
    await assert.rejects(operations.operatorDeliveryFunding(session, id, "USD"), { status: 400 });
    await assert.rejects(operations.storeDeliveryFunding(session, id, "USD"), { status: 400 });
    await assert.rejects(operations.proposeDeliveryFunding(session, id, proposal), { status: 400 });
    await assert.rejects(operations.consentStoreDeliveryFunding(session, id, version), { status: 400 });
  }
  for (const currency of ["usd", "US", "USDD", ""]) {
    await assert.rejects(operations.operatorDeliveryFunding(session, 10, currency), { status: 400 });
    await assert.rejects(operations.proposeDeliveryFunding(session, 10, { ...proposal, currency }), { status: 400 });
  }
  for (const input of [
    { ...proposal, sponsor: "customer" }, { ...proposal, requestId: "invalid" },
    { ...proposal, previousVersionId: "invalid" }, { ...proposal, extra: true },
  ]) {
    await assert.rejects(operations.proposeDeliveryFunding(session, 10, input), { status: 400 });
  }
  await assert.rejects(operations.consentStoreDeliveryFunding(session, 10, "invalid"), { status: 400 });
  await assert.rejects(operations.activateDeliveryFunding(session, "invalid", { requestId: request }), { status: 400 });
  await assert.rejects(operations.activateDeliveryFunding(session, version, { requestId: "invalid" }), { status: 400 });
  assert.equal(calls.length, 0);
});

test("funding requests preserve HTTP failure statuses without retry", async () => {
  for (const status of [404, 409, 503]) {
    const { operations, calls } = fixture(null, status);
    await assert.rejects(operations.operatorDeliveryFunding(session, 10, "USD"), { status });
    await assert.rejects(operations.storeDeliveryFunding(session, 10, "USD"), { status });
    await assert.rejects(operations.proposeDeliveryFunding(session, 10, proposal), { status });
    await assert.rejects(operations.consentStoreDeliveryFunding(session, 10, version), { status });
    await assert.rejects(operations.activateDeliveryFunding(session, version, { requestId: request }), { status });
    assert.equal(calls.length, 5);
  }
});
