import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "subscription-features.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: {
    module: ts.ModuleKind.ESNext,
    target: ts.ScriptTarget.ES2022,
  },
});
const {
  parseSubscriptionFeatureEntitlement,
  evaluateSubscriptionFeatureUsage,
} = await import(
  `data:text/javascript;base64,${Buffer.from(outputText).toString("base64")}`
);

test("metered feature calculates exact remaining quota and BigInt overage", () => {
  const orders = parseSubscriptionFeatureEntitlement({
    featureCode: "orders",
    kind: "metered",
    available: true,
    freeQuota: 15,
    usedCount: 18,
    overageRateBps: 170,
    overageUnitMinor: 2500,
    overageCurrency: "YER-ADEN",
  });
  const evalResult = evaluateSubscriptionFeatureUsage(orders);
  assert.equal(evalResult.remaining, 0);
  assert.equal(evalResult.overageUnits, 3);
  assert.equal(evalResult.nextUnitBillable, true);
  assert.equal(evalResult.projectedOverageMinor, 7500n);
  assert.equal(evalResult.projectedOverageCurrency, "YER-ADEN");
});

test("capacity and toggle features enforce structural invariants", () => {
  const staff = parseSubscriptionFeatureEntitlement({
    featureCode: "staff_accounts",
    kind: "capacity",
    available: true,
    freeQuota: 5,
    usedCount: 3,
    overageRateBps: null,
    overageUnitMinor: null,
    overageCurrency: null,
  });
  const staffEval = evaluateSubscriptionFeatureUsage(staff);
  assert.equal(staffEval.remaining, 2);
  assert.equal(staffEval.nextUnitBillable, false);
  assert.equal(staffEval.projectedOverageMinor, null);

  assert.throws(() =>
    parseSubscriptionFeatureEntitlement({
      featureCode: "custom_domain",
      kind: "toggle",
      available: true,
      freeQuota: 1,
      usedCount: 0,
      overageRateBps: null,
      overageUnitMinor: null,
      overageCurrency: null,
    }),
  );
  assert.throws(() =>
    parseSubscriptionFeatureEntitlement({
      featureCode: "products",
      kind: "capacity",
      available: true,
      freeQuota: 100,
      usedCount: 0,
      overageRateBps: 100,
      overageUnitMinor: null,
      overageCurrency: null,
    }),
  );
});
