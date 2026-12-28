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
const {
  parseStockShipmentDiscrepancy,
  validReportShipmentDiscrepancyInput,
  validReviewShipmentDiscrepancyInput,
} = await import("./shipment-discrepancies.ts");

const reqId = "00000000-0000-4000-8000-000000000001";
const shipId = "00000000-0000-4000-8000-000000000002";
const lotId = "00000000-0000-4000-8000-000000000003";
const evId = "00000000-0000-4000-8000-000000000004";
const ts = "2026-12-28T16:00:00Z";

test("validReportShipmentDiscrepancyInput validates kinds and allocations", () => {
  assert.equal(
    validReportShipmentDiscrepancyInput({
      requestId: reqId,
      kind: "damaged",
      quantity: 2,
      reason: "تلف أثناء النقل",
      lotId,
    }),
    true,
  );
  assert.equal(
    validReportShipmentDiscrepancyInput({
      requestId: reqId,
      kind: "over",
      quantity: 1,
      reason: "زيادة عند الفرز",
    }),
    true,
  );
  assert.equal(
    validReportShipmentDiscrepancyInput({
      requestId: reqId,
      kind: "over",
      quantity: 1,
      reason: "زيادة",
      lotId,
    }),
    false,
  );
  assert.equal(
    validReportShipmentDiscrepancyInput({
      requestId: reqId,
      kind: "short",
      quantity: 1,
      reason: " نقص ",
    }),
    false,
  );
});

test("validReviewShipmentDiscrepancyInput requires trimmed note and decision", () => {
  assert.equal(
    validReviewShipmentDiscrepancyInput({
      requestId: reqId,
      decision: "approve",
      reviewNote: "اعتماد بعد المراجعة",
    }),
    true,
  );
  assert.equal(
    validReviewShipmentDiscrepancyInput({
      requestId: reqId,
      decision: "reject",
      reviewNote: "مرفوض",
    }),
    true,
  );
  assert.equal(
    validReviewShipmentDiscrepancyInput({
      requestId: reqId,
      decision: "other",
      reviewNote: "ملاحظة",
    }),
    false,
  );
});

test("parseStockShipmentDiscrepancy validates pending and approved shapes", () => {
  const pending = parseStockShipmentDiscrepancy(
    {
      id: reqId,
      shipmentId: shipId,
      storeId: 10,
      itemId: 20,
      kind: "short",
      quantity: 1,
      reason: "نقص كرتون",
      status: "pending_review",
      reportedBy: "5",
      reportedAt: ts,
    },
    10,
    20,
    shipId,
  );
  assert.equal(pending.kind, "short");

  const approved = parseStockShipmentDiscrepancy(
    {
      id: reqId,
      shipmentId: shipId,
      storeId: 10,
      itemId: 20,
      kind: "damaged",
      quantity: 2,
      reason: "كسر",
      status: "approved",
      reportedBy: "5",
      reportedAt: ts,
      reviewedBy: "6",
      reviewedAt: ts,
      reviewNote: "تم الاعتماد",
      shipmentEventId: evId,
    },
    10,
    20,
    shipId,
  );
  assert.equal(approved.reviewedBy, "6");

  assert.throws(() =>
    parseStockShipmentDiscrepancy(
      {
        id: reqId,
        shipmentId: shipId,
        storeId: 10,
        itemId: 20,
        kind: "over",
        quantity: 1,
        reason: "زيادة",
        status: "approved",
        reportedBy: "5",
        reportedAt: ts,
      },
      10,
      20,
      shipId,
    ),
  );
});
