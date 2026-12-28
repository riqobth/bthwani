import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (
      (specifier.startsWith("./") || specifier.startsWith("../")) &&
      !specifier.endsWith(".ts") &&
      !specifier.endsWith(".mjs") &&
      !specifier.endsWith(".js")
    ) {
      return nextResolve(`${specifier}.ts`, context);
    }
    return nextResolve(specifier, context);
  },
});

const {
  validReconciliationNote,
  parseProviderReconciliationRun,
  parseProviderReconciliationDiscrepancy,
} = await import("./provider-reconciliation.ts");

test("validReconciliationNote enforces length and control chars", () => {
  assert.equal(validReconciliationNote("تمت المراجعة مع كشف المزود"), true);
  assert.equal(validReconciliationNote("no"), false);
  assert.equal(validReconciliationNote("bad\nnote"), false);
});

test("parseProviderReconciliationRun validates run and nested discrepancies", () => {
  const disc = {
    id: 1,
    runId: 10,
    provider: "synthetic-a",
    flowKind: "topup",
    referenceKey: "00000000-0000-4000-8000-000000000001",
    discrepancyKind: "stale_pending_topup",
    currency: "YER",
    expectedMinor: 1000,
    ledgerMinor: 0,
    detail: "Topup remains pending confirmation from payment provider",
    acknowledgedAt: null,
    acknowledgedBy: null,
    acknowledgementNote: null,
  };
  const run = {
    id: 10,
    runDate: "2026-12-28",
    provider: "all",
    triggerKind: "scheduled_daily",
    triggeredBy: null,
    checkedPayouts: 2,
    checkedTopups: 3,
    discrepancyCount: 1,
    status: "discrepancies_found",
    createdAt: "2026-12-28T06:00:00Z",
    discrepancies: [disc],
  };
  assert.deepEqual(parseProviderReconciliationDiscrepancy(disc), disc);
  assert.deepEqual(parseProviderReconciliationRun(run), run);
  assert.throws(() => parseProviderReconciliationRun({ ...run, runDate: "bad" }));
});
