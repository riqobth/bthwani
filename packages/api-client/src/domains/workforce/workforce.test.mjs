import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (
      (specifier.startsWith("./") || specifier.startsWith("../")) &&
      !/\.(ts|mjs|js)$/.test(specifier)
    )
      return nextResolve(`${specifier}.ts`, context);
    return nextResolve(specifier, context);
  },
});
const { workforceOperations } = await import("./workforce.ts");

function makeContext(handler) {
  return {
    api: {
      GET: (path, opts) => handler("GET", path, opts),
      POST: (path, opts) => handler("POST", path, opts),
      PUT: (path, opts) => handler("PUT", path, opts),
      DELETE: (path, opts) => handler("DELETE", path, opts),
    },
    headers: () => ({ Authorization: "Bearer test" }),
    writeHeaders: () => ({ Authorization: "Bearer test", "X-CSRF-Token": "csrf" }),
    bounded: async (fn) => fn(new AbortController().signal),
  };
}

const session = { token: "t" };

test("rejects company employee response with unexpected store scope", async () => {
  const ops = workforceOperations(
    makeContext(async () => ({
      response: { ok: true, status: 200 },
      data: { id: 1, scope: "store", storeId: 5 },
    })),
  );
  await assert.rejects(() => ops.getCompanyEmployee(session, 1), { status: 502 });
});

test("rejects store employee response belonging to another store", async () => {
  const ops = workforceOperations(
    makeContext(async () => ({
      response: { ok: true, status: 200 },
      data: { id: 2, scope: "store", storeId: 99 },
    })),
  );
  await assert.rejects(() => ops.getStoreEmployee(session, 5, 2), { status: 502 });
});

test("passes filters and headers cleanly for listCompanyEmployees and listStoreEmployees", async () => {
  const calls = [];
  const ops = workforceOperations(
    makeContext(async (method, path, opts) => {
      calls.push({ method, path, opts });
      return {
        response: { ok: true, status: 200 },
        data: { items: [], total: 0, offset: 0, hasMore: false },
      };
    }),
  );
  await ops.listCompanyEmployees(session, { status: "active", q: "أحمد" });
  await ops.listStoreEmployees(session, 7, { status: "ended" });

  assert.equal(calls.length, 2);
  assert.equal(calls[0].path, "/operator/company/employees");
  assert.deepEqual(calls[0].opts.params.query, { status: "active", q: "أحمد" });
  assert.equal(calls[1].path, "/merchant/stores/{storeId}/employees");
  assert.deepEqual(calls[1].opts.params.path, { storeId: 7 });
  assert.deepEqual(calls[1].opts.params.query, { status: "ended" });
});

test("forwards HTTP 409 conflict cleanly on save", async () => {
  const ops = workforceOperations(
    makeContext(async () => ({
      response: { ok: false, status: 409 },
      data: undefined,
    })),
  );
  await assert.rejects(
    () =>
      ops.updateStoreEmployee(session, 7, 1, {
        commandId: "11111111-1111-4111-8111-111111111111",
        expectedRevision: "1",
        fullName: "خالد",
        jobTitle: "بائع",
        startDate: "2026-01-01",
      }),
    { status: 409 },
  );
});
