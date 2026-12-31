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
const { accountingOperations } = await import("./accounting.ts");

function makeContext(handler) {
  return {
    api: {
      GET: (path, opts) => handler("GET", path, opts),
      POST: (path, opts) => handler("POST", path, opts),
    },
    headers: () => ({ Authorization: "Bearer test" }),
    writeHeaders: () => ({ Authorization: "Bearer test", "X-CSRF": "1" }),
    bounded: async (fn) => fn(new AbortController().signal),
  };
}

const session = { token: "t" };

test("rejects merchant private book response if scope is company", async () => {
  const ops = accountingOperations(
    makeContext(async () => ({
      response: { ok: true, status: 200 },
      data: { bookId: 1, scope: "company", totalsByCurrency: [] },
    })),
  );
  await assert.rejects(() => ops.getMyAccountingSummary(session), { status: 502 });
});

test("rejects company book response if scope is merchant_private", async () => {
  const ops = accountingOperations(
    makeContext(async () => ({
      response: { ok: true, status: 200 },
      data: { bookId: 2, scope: "merchant_private", totalsByCurrency: [] },
    })),
  );
  await assert.rejects(() => ops.getCompanyAccountingSummary(session), { status: 502 });
});

test("reads employee wage summary from company accounting endpoint", async () => {
  const ops = accountingOperations(
    makeContext(async (method, path, opts) => {
      assert.equal(method, "GET");
      assert.equal(path, "/operator/company/accounting/employees/{id}/wages");
      assert.deepEqual(opts.params.path, { id: 5 });
      return {
        response: { ok: true, status: 200 },
        data: { employeeId: 5, periodKey: "2026-12", byCurrency: [{ currency: "YER", accruedMinor: 120000, paidMinor: 0, advancesMinor: 30000 }] },
      };
    }),
  );
  const res = await ops.getCompanyEmployeeWageSummary(session, 5, { currency: "YER", period: "2026-12" });
  assert.equal(res.byCurrency[0].accruedMinor, 120000);
  assert.equal(res.byCurrency[0].advancesMinor, 30000);
});
