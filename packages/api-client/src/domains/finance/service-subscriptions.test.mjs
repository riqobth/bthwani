import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
function loadTs(rel) {
  const full = path.resolve(dir, rel);
  const src = fs.readFileSync(full, "utf8");
  const { outputText } = ts.transpileModule(src, {
    compilerOptions: {
      module: ts.ModuleKind.ESNext,
      target: ts.ScriptTarget.ES2022,
    },
  });
  return outputText;
}

const {
  parseServiceSubscription,
  parseSubscriptionInvoice,
  validSubscriptionReason,
} = await import(
  `data:text/javascript;base64,${Buffer.from(
    loadTs("./service-subscriptions.ts")
      .replace("../../service-error", "./service-error.ts")
      .replace("../../validation/primitives", "./primitives.ts"),
  ).toString("base64")}`
).catch(async () => {
  // Fallback: inline minimal helpers for direct node --test execution
  const stub = `
    class ServiceError extends Error { constructor(status) { super(String(status)); this.status = status; } }
    const record = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
    const storeId = (v) => typeof v === 'number' && Number.isSafeInteger(v) && v > 0;
  `;
  const code = loadTs("./service-subscriptions.ts")
    .replace(/import\s+\{[^}]+\}\s+from\s+["'][^"']+["'];?/g, "");
  return import(
    `data:text/javascript;base64,${Buffer.from(`${stub}\n${code}`).toString("base64")}`
  );
});

test("parseServiceSubscription accepts grace_period with active entitlement", () => {
  const invoice = {
    id: 11,
    subscriptionId: 5,
    periodStart: "2026-12-01T00:00:00Z",
    periodEnd: "2026-12-31T00:00:00Z",
    amountMinor: 500000,
    currency: "YER",
    invoiceState: "past_due",
    dueAt: "2026-12-04T00:00:00Z",
    paidAt: null,
    pastDueAt: "2026-12-05T00:00:00Z",
    voidedAt: null,
    failureReason: "فشل التحصيل التجريبي",
    createdAt: "2026-12-01T00:00:00Z",
    updatedAt: "2026-12-05T00:00:00Z",
  };
  const sub = {
    id: 5,
    subscriberKind: "store",
    subscriberId: 902002,
    planCode: "merchant_pro",
    planLabel: "باقة التاجر الاحترافية",
    currency: "YER",
    priceMinor: 500000,
    entitlementState: "grace_period",
    entitlementActive: true,
    gracePeriodDays: 7,
    currentPeriodStart: "2026-12-01T00:00:00Z",
    currentPeriodEnd: "2026-12-31T00:00:00Z",
    graceEndsAt: "2026-12-12T00:00:00Z",
    revision: 2,
    createdAt: "2026-12-01T00:00:00Z",
    updatedAt: "2026-12-05T00:00:00Z",
    invoices: [invoice],
  };
  assert.deepEqual(parseSubscriptionInvoice(invoice), invoice);
  assert.deepEqual(parseServiceSubscription(sub), sub);
  assert.throws(() =>
    parseServiceSubscription({ ...sub, entitlementState: "unknown" }),
  );
  assert.throws(() =>
    parseSubscriptionInvoice({ ...invoice, invoiceState: "invalid" }),
  );
});

test("validSubscriptionReason enforces bounds and forbids control characters", () => {
  assert.equal(validSubscriptionReason("  فشل التحصيل  "), true);
  assert.equal(validSubscriptionReason("ab"), false);
  assert.equal(validSubscriptionReason("bad\nreason"), false);
});
