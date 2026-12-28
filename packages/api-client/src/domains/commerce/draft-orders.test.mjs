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

const { parseDraftOrder, parseConfirmDraftOrderResult } = await import(
  "./draft-orders.ts"
);

test("parseDraftOrder enforces non-reserving invariant and line math", () => {
  const valid = {
    id: 1,
    storeId: 10,
    storeName: "Demo Store",
    reviewToken: "00000000-0000-4000-8000-000000000123",
    reviewPath: "/draft-orders/00000000-0000-4000-8000-000000000123",
    status: "open",
    currency: "YER",
    subtotalMinor: 1000,
    note: "Call before pickup",
    expiresAt: "2026-12-29T12:00:00Z",
    revision: "1",
    createdAt: "2026-12-28T12:00:00Z",
    convertedOrderId: null,
    reservesStockOrFunds: false,
    itemsAvailable: true,
    items: [
      {
        itemId: 5,
        title: "Coffee",
        quantity: 2,
        unitPriceMinor: 500,
        lineTotalMinor: 1000,
      },
    ],
  };
  assert.deepEqual(parseDraftOrder(valid), valid);
  assert.throws(() => parseDraftOrder({ ...valid, reservesStockOrFunds: true }));
  assert.throws(() =>
    parseDraftOrder({
      ...valid,
      items: [{ ...valid.items[0], lineTotalMinor: 999 }],
    }),
  );
});

test("parseConfirmDraftOrderResult validates converted shape", () => {
  const res = { draftOrderId: 1, orderId: 99, status: "converted" };
  assert.deepEqual(parseConfirmDraftOrderResult(res), res);
  assert.throws(() => parseConfirmDraftOrderResult({ ...res, status: "open" }));
});
