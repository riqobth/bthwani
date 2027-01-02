import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

// The client uses extensionless imports for Metro and Vite.
registerHooks({
  resolve(specifier, context, next) {
    try {
      return next(specifier, context);
    } catch (error) {
      if (specifier.startsWith(".") && !/\.[a-z]+$/i.test(specifier))
        return next(specifier + ".ts", context);
      throw error;
    }
  },
});
const { parseActiveServiceAreas } = await import("../domains/geography/geography-validation.ts");
const { parseOperatorOrderItems } = await import("../domains/commerce/operator-order-items-validation.ts");
const { parseOrderTenderSplit } = await import("../domains/commerce/order-payment-validation.ts");
const { parseStorePerformance } = await import("../read-models/analytics-validation.ts");
const { validOperatorOrderMonitorPage } = await import("../domains/commerce/operator-order-monitor-validation.ts");
const { ServiceError } = await import("../service-error.ts");
const { parseReviewedCheckout } = await import("../domains/commerce/commerce-validation.ts");
const { parseReturnPaymentEvidence } = await import("../domains/finance/finance-validation.ts");
const { parseCatalogueImportJob } = await import("../domains/catalog/catalogue-operations.ts");
const { validPurchaseCancellationInput } = await import("../domains/inventory/inventory-purchases-validation.ts");

const { parseOffer } = await import("../domains/catalog/catalog-validation.ts");
const { parseVariableOffer, reviewedMeasurement } = await import("../domains/catalog/measured-quantity.ts");

const invalid = fn => assert.throws(fn, error => error instanceof ServiceError && error.status === 503);
const area = { cityId: 1, countryCode: "YE", cityName: "مدينة", serviceAreaId: 2, serviceAreaName: "منطقة" };
const split = { walletMinor: 30, cashMinor: 70, currency: "YER", state: "wallet_held" };

test("public offers accept pickup identities and reject stock balances", () => {
  const branch = "00000000-0000-4000-8000-000000000001";
  const offer = { id: 1, storeId: 2, title: "Tea", unit: "piece", priceMinor: 100, currency: "YER",
    centralPickup: false, pickupBranchIds: [branch] };
  assert.deepEqual(parseOffer(offer), offer);
  assert.deepEqual(parseOffer({ ...offer, purchaseLimit: 2 }), { ...offer, purchaseLimit: 2 });
  for (const purchaseLimit of [0, -1, 1.5, null, "2", 2147483648])
    invalid(() => parseOffer({ ...offer, purchaseLimit }));
  invalid(() => parseOffer({ ...offer, stockQty: 7 }));
  invalid(() => parseOffer({ ...offer, pickupBranchIds: [branch, branch] }));
  invalid(() => parseOffer({ ...offer, centralPickup: undefined }));
});

test("measured offers price the requested amount without exposing a stock balance", () => {
  const branch = "00000000-0000-4000-8000-000000000001";
  const offer = { storeId: 2, itemId: 1, title: "Rice", kind: "mass", baseUnit: "غ", basisBase: 1000,
    rateMinor: 200, currency: "YER", revision: "1", centralPickup: false, pickupBranchIds: [branch] };
  assert.deepEqual(parseVariableOffer(offer, 2), offer);
  const limited = { ...offer, purchaseLimit: 1000 };
  assert.deepEqual(parseVariableOffer(limited, 2), limited);
  assert.equal(reviewedMeasurement(limited, 1000, branch)?.amountMinor, 200);
  assert.equal(reviewedMeasurement(limited, 1001, branch), null);
  invalid(() => parseVariableOffer({ ...offer, purchaseLimit: 0 }, 2));
  invalid(() => parseVariableOffer({ ...offer, availableBase: 5000 }, 2));
  assert.equal(reviewedMeasurement(offer, 1000), null);
  assert.equal(reviewedMeasurement(offer, 1000, branch)?.amountMinor, 200);
  assert.equal(reviewedMeasurement(offer, 1001, branch), null);
  const owner = { storeId: 2, itemId: 1, title: "Rice", kind: "mass", baseUnit: "غ", basisBase: 1000,
    rateMinor: 200, currency: "YER", revision: "1", availableBase: 5000, centralAvailableBase: 5000,
    pickupStock: [], stockId: branch, available: true };
  assert.deepEqual(parseVariableOffer(owner, 2, true), owner);
});

test("purchase cancellation validates the same bounded input used by the API and recovery", () => {
  const input = {
    requestId: "00000000-0000-4000-8000-000000000001",
    stockId: "00000000-0000-4000-8000-000000000002",
    quantity: 2147483647,
  };
  assert.equal(validPurchaseCancellationInput(input), true);
  for (const invalid of [null, { ...input, quantity: 0 }, { ...input, quantity: 2147483648 },
    { ...input, requestId: "00000000-0000-0000-0000-000000000000" }, { ...input, extra: true }])
    assert.equal(validPurchaseCancellationInput(invalid), false);
});

test("catalogue import receipts identify the confirmed row and original revision", () => {
  const command = { title: "Item", input: { requestId: "00000000-0000-4000-8000-000000000002",
    variantId: 2, unit: "unit", priceMinor: 100, currency: "USD", stockQty: 5, available: true },
    update: { itemId: 3, title: "Item", revision: "1" } };
  const job = { requestId: "00000000-0000-4000-8000-000000000001", commands: [command],
    next: 1, rejection: null, closed: true, receipts: [{ index: 0, itemId: 3, revision: "2" }] };
  assert.deepEqual(parseCatalogueImportJob(job), job);
  invalid(() => parseCatalogueImportJob({ ...job, receipts: [{ index: 0, itemId: 4, revision: "2" }] }));
  invalid(() => parseCatalogueImportJob({ ...job, receipts: [{ index: 1, itemId: 3, revision: "2" }] }));
  invalid(() => parseCatalogueImportJob({ ...job, receipts: [{ index: 0, itemId: 3, revision: "0" }] }));
  assert.deepEqual(parseCatalogueImportJob({ ...job, receipts: [] }).receipts, []);
});

test("reviewed checkout preserves the payable total and rejects impossible totals", () => {
  const body = {
    requestId: "00000000-0000-4000-8000-000000000001", storeId: 1,
    items: [{ itemId: 2, quantity: 2, expected: { title: "Item", unit: "unit", priceMinor: 100, currency: "USD" } }],
    couponCode: "SAVE", expectedTotalMinor: 175,
  };
  assert.equal(parseReviewedCheckout(body).expectedTotalMinor, 175);
  const draftToken = "00000000-0000-4000-8000-000000000002";
  assert.equal(parseReviewedCheckout({ ...body, draftToken }).draftToken, draftToken);
  invalid(() => parseReviewedCheckout({ ...body, draftToken: "invalid" }));
  const { expectedTotalMinor, ...withoutTotal } = body;
  invalid(() => parseReviewedCheckout(withoutTotal));
  invalid(() => parseReviewedCheckout({ ...body, items: [{ itemId: 2, quantity: 2 }] }));
  invalid(() => parseReviewedCheckout({ ...body, expectedTotalMinor: 201 }));
  invalid(() => parseReviewedCheckout({ ...body, expectedTotalMinor: -1 }));
  const { couponCode, ...withoutCoupon } = body;
  invalid(() => parseReviewedCheckout(withoutCoupon));
  const delivery = { ...body, handoverMethod: "delivery", deliverySource: "bthwani",
    deliveryDestination: { serviceAreaId: 1, address: "Address", recipientName: "Recipient" } };
  invalid(() => parseReviewedCheckout({ ...delivery, expectedTotalMinor: 0 }));
  const mixed = { ...delivery, paymentMode: "mixed", walletMinor: 175 };
  invalid(() => parseReviewedCheckout(mixed));
  assert.equal(parseReviewedCheckout({ ...mixed, walletMinor: 174 }).walletMinor, 174);
});

test("public and Store area lists reject duplicate identities", () => {
  assert.deepEqual(parseActiveServiceAreas([area]), [area]);
  assert.deepEqual(parseActiveServiceAreas([]), []);
  invalid(() => parseActiveServiceAreas([area, { ...area, serviceAreaName: "أخرى" }]));
  invalid(() => parseActiveServiceAreas([{ ...area, cityId: 0 }]));
});

test("operator item snapshots must belong to the requested order", () => {
  const item = { itemId: 3, title: "صنف", unit: "قطعة", unitPriceMinor: 10, quantity: 2, lineTotalMinor: 20 };
  assert.deepEqual(parseOperatorOrderItems({ orderId: 2, items: [item] }, 2), { orderId: 2, items: [item] });
  invalid(() => parseOperatorOrderItems({ orderId: 1, items: [item] }, 2));
  invalid(() => parseOperatorOrderItems({ orderId: 2, items: [item, item] }, 2));
  invalid(() => parseOperatorOrderItems({ orderId: 2, items: [] }, 2));
});

test("order and monitor payment splits enforce the same total and currency", () => {
  assert.deepEqual(parseOrderTenderSplit(split, 100, "YER"), split);
  invalid(() => parseOrderTenderSplit(split, 101, "YER"));
  invalid(() => parseOrderTenderSplit(split, 100, "USD"));
  const row = { id: 1, storeId: 2, storeName: "متجر", status: "pending", currency: "YER",
    totalMinor: 100, revision: "1", createdAt: "2026-01-01T00:00:00Z",
    handoverMethod: "delivery", deliverySource: "bthwani", paymentSplit: split };
  assert.equal(validOperatorOrderMonitorPage({ items: [row], more: false }, {}), true);
  const pickup = { ...row, handoverMethod: "pickup" };
  delete pickup.deliverySource;
  assert.equal(validOperatorOrderMonitorPage({ items: [pickup], more: false }, {}), true);
  assert.equal(validOperatorOrderMonitorPage({ items: [{ ...pickup, deliverySource: "bthwani" }], more: false }, {}), false);
  assert.equal(validOperatorOrderMonitorPage({ items: [{ ...row, totalMinor: 101 }], more: false }, {}), false);
});

test("analytics validates the same order status counts and time window", () => {
  const performance = { storeId: 1, days: 7, from: "2026-01-01T00:00:00Z", until: "2026-01-08T00:00:00Z",
    counts: { pending: 0, accepted: 0, ready: 0, completed: 0, cancelled: 0, rejected: 0 },
    completedSales: [], topItems: [] };
  assert.deepEqual(parseStorePerformance(performance, 1, 7), performance);
  invalid(() => parseStorePerformance({ ...performance, storeId: 2 }, 1, 7));
  invalid(() => parseStorePerformance({ ...performance, counts: { ...performance.counts, unknown: 1 } }, 1, 7));
});

test("mixed return evidence preserves and validates the original payment shares", () => {
  const row = {
    orderId: 1, storeId: 2, itemId: 3, title: "Item", unit: "unit",
    soldQuantity: 4, returnedQuantity: 2, condition: "apparently_intact",
    inspectedAt: "2026-01-02T00:00:00Z", reason: "damaged_item", currency: "USD",
    orderTotalMinor: 400, lineTotalMinor: 400, paymentState: "settled",
    holdEntryId: 10, releaseEntryId: null, settlementEntryId: 11,
    paymentAllocation: { walletMinor: 250, cashMinor: 150, collectionEntryId: 12 },
  };
  const page = { items: [row], more: false };
  assert.deepEqual(parseReturnPaymentEvidence(page), page);
  const preview = { amountMinor: 200, walletMinor: 125, cashMinor: 75 };
  const withPreview = { ...page, items: [{ ...row, refundAllocationPreview: preview }] };
  assert.deepEqual(parseReturnPaymentEvidence(withPreview), withPreview);
  invalid(() => parseReturnPaymentEvidence({ ...page, items: [{ ...row,
    refundAllocationPreview: { ...preview, walletMinor: 124, cashMinor: 76 } }] }));
  invalid(() => parseReturnPaymentEvidence({ ...page, items: [{ ...row, paymentState: "held",
    settlementEntryId: null, refundAllocationPreview: preview }] }));

  invalid(() => parseReturnPaymentEvidence({ ...page, items: [{ ...row,
    paymentAllocation: { ...row.paymentAllocation, cashMinor: 151 } }] }));
  invalid(() => parseReturnPaymentEvidence({ ...page, items: [{ ...row,
    paymentAllocation: { ...row.paymentAllocation, collectionEntryId: null } }] }));
});

test("cash evidence distinguishes collection and settlement without a wallet hold", () => {
  const row = {
    orderId: 1, storeId: 2, itemId: 3, title: "Item", unit: "unit",
    soldQuantity: 4, returnedQuantity: 2, condition: "apparently_intact",
    inspectedAt: "2026-01-02T00:00:00Z", reason: "damaged_item", currency: "USD",
    orderTotalMinor: 400, lineTotalMinor: 400, paymentState: "collected",
    holdEntryId: null, releaseEntryId: null, settlementEntryId: null,
    paymentAllocation: { walletMinor: 0, cashMinor: 400, collectionEntryId: 12 },
  };
  assert.equal(parseReturnPaymentEvidence({ items: [row], more: false }).items[0].paymentState, "collected");
  const settled = { ...row, paymentState: "settled", settlementEntryId: 13 };
  assert.equal(parseReturnPaymentEvidence({ items: [settled], more: false }).items[0].paymentState, "settled");
  invalid(() => parseReturnPaymentEvidence({ items: [{ ...settled, holdEntryId: 14 }], more: false }));
  invalid(() => parseReturnPaymentEvidence({ items: [{ ...row, paymentAllocation: {
    ...row.paymentAllocation, collectionEntryId: null } }], more: false }));
});
