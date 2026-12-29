import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

// The application uses Metro's extensionless TypeScript imports.
registerHooks({
  resolve(specifier, context, next) {
    try {
      return next(specifier, context);
    } catch (error) {
      if (specifier.startsWith(".") && !/\.[a-z]+$/i.test(specifier))
        return next(`${specifier}.ts`, context);
      throw error;
    }
  },
});
const {
  discrepancySlot, lotCountSlot, shipmentSlot, stockCountSlot, stockLotSlot, stockReceiptSlot, stockTransferSlot,
} = await import("./stock-command-slots.ts");
const { purchaseBatchSlot, purchaseOrderSlot } = await import("../purchases/purchase-command-slots.ts");
const root = "11111111-1111-4111-8111-111111111111";
const other = "22222222-2222-4222-8222-222222222222";
const command = {
  storeId: 1,
  itemId: 2,
  stockId: root,
  input: {
    requestId: "33333333-3333-4333-8333-333333333333",
    expectedMovement: "1",
    lotId: null,
    physicalQty: 3,
    reason: "Synthetic count",
  },
};

test("lot count recovery accepts branch locations and rejects invalid stock identities", () => {
  const values = new Map();
  const storage = {
    read: (key) => values.get(key) ?? null,
    write: (key, value) => {
      values.set(key, value);
    },
    clear: (key) => {
      values.delete(key);
    },
  };
  const slot = lotCountSlot("account", root, storage);
  assert.equal(
    slot.write({ ...command, stockId: "00000000-0000-0000-0000-000000000000" }),
    false,
  );
  // A branch stock location can differ from the central stock used as the slot key.
  const { reason, ...withoutReason } = command.input;
  assert.equal(slot.write({ ...command, input: withoutReason }), false);
  const branchCommand = { ...command, stockId: other };
  assert.equal(slot.write(branchCommand), true);
  assert.deepEqual(slot.read(), branchCommand);
});

test("inventory command slots preserve stored keys and reject invalid intents", () => {
  const values = new Map();
  const storage = {
    read: (key) => values.get(key) ?? null,
    write: (key, value) => values.set(key, value),
    clear: (key) => values.delete(key),
  };
  const requestId = "33333333-3333-4333-8333-333333333333";
  const base = { storeId: 1, itemId: 2 };
  const cases = [
    ["stock-transfer", stockTransferSlot("account", root, storage), root,
      { ...base, input: { requestId, branchId: other, direction: "to_branch", quantity: 2, revision: "1" } }],
    ["stock-count", stockCountSlot("account", root, storage), root,
      { ...base, input: { requestId, stockId: root, expectedMovement: "1", physicalQty: 2, reason: "Synthetic count" } }],
    ["stock-receipt", stockReceiptSlot("account", root, storage, undefined, other), `${root}.${other}`,
      { ...base, input: { requestId, stockId: root, branchId: other, quantity: 2, reference: "receipt" } }],
    ["stock-lot", stockLotSlot("account", root, storage), root,
      { ...base, input: { requestId, stockId: other, lotId: root, expectedQuantity: 4, quantity: 2, reason: "damaged" } }],
    ["stock-shipment", shipmentSlot("account", root, storage), root,
      { ...base, stockId: root, input: { requestId, stockId: root, branchId: other, action: "dispatch", quantity: 2, reference: "shipment" } }],
    ["shipment-discrepancy", discrepancySlot("account", root, storage), root,
      { ...base, stockId: root, shipmentId: other, kind: "report",
        input: { requestId, kind: "damaged", quantity: 1, reason: "Crushed box", untracked: true } }],
    ["shipment-discrepancy", discrepancySlot("account", root, storage), root,
      { ...base, stockId: root, shipmentId: other, kind: "review", discrepancyId: root,
        input: { requestId, decision: "approve", reviewNote: "Checked box" } }],
    ["lot-count", lotCountSlot("account", root, storage), root, command],
    ["purchase-order", purchaseOrderSlot("account", root, storage), root,
      { ...base, stockId: root, kind: "cancel", orderId: other, input: { requestId, stockId: root, quantity: 2 } }],
    ["purchase-order", purchaseOrderSlot("account", root, storage), root,
      { ...base, stockId: root, kind: "create", input: { requestId, supplierId: other, supplier: "Supplier", quantity: 2 } }],
    ["purchase-order", purchaseOrderSlot("account", root, storage), root,
      { ...base, stockId: root, kind: "receive", orderId: other,
        input: { requestId, stockId: root, quantity: 2, reference: "receipt" }, lot: { lotCode: "lot" } }],
    ["purchase-order", purchaseOrderSlot("account", root, storage), root,
      { ...base, stockId: root, kind: "reject", orderId: other,
        input: { requestId, stockId: root, quantity: 2, reference: "delivery", reason: "damaged" } }],
    ["purchase-order", purchaseOrderSlot("account", root, storage), root,
      { ...base, stockId: root, kind: "supplier", input: { requestId, name: "Supplier" } }],
    ["purchase-order", purchaseOrderSlot("account", root, storage), root,
      { ...base, stockId: root, kind: "supplier-status", input: { requestId, supplierId: other, revision: "1", active: false } }],
    ["purchase-batch", purchaseBatchSlot("account", 1, storage), "1",
      { requestId, supplierId: other, lines: [{ itemId: 2, quantity: 2 }] }],
  ];
  for (const [prefix, slot, entity, intent] of cases) {
    const key = `bthwani.merchant.${prefix}.v1.account.${entity}`;
    assert.equal(slot.write(intent), true, prefix);
    assert.deepEqual(JSON.parse(values.get(key)), intent, prefix);
    assert.deepEqual(slot.read(), intent, prefix);
    slot.remove(other);
    assert.deepEqual(slot.read(), intent, prefix);
    slot.remove(requestId);
    assert.equal(slot.read(), null, prefix);
    values.set(key, "{broken");
    assert.equal(slot.read(), "unavailable", prefix);
    assert.equal(slot.write(intent), false, prefix);
    values.delete(key);
  }
});

test("purchase recovery rejects invalid cancellation and supplier revisions", () => {
  const values = new Map();
  const storage = {
    read: (key) => values.get(key) ?? null,
    write: (key, value) => values.set(key, value),
    clear: (key) => values.delete(key),
  };
  const slot = purchaseOrderSlot("account", root, storage, "device");
  const base = { storeId: 1, itemId: 2, stockId: root };
  const requestId = "33333333-3333-4333-8333-333333333333";
  assert.equal(slot.write({ ...base, kind: "cancel", orderId: other,
    input: { requestId: "00000000-0000-0000-0000-000000000000", stockId: root, quantity: 1 } }), false);
  assert.equal(slot.write({ ...base, kind: "cancel", orderId: other,
    input: { requestId, stockId: other, quantity: 1 } }), false);
  assert.equal(slot.write({ ...base, kind: "supplier-status",
    input: { requestId, supplierId: other, revision: "9223372036854775808", active: true } }), false);
  assert.equal(slot.write({ ...base, kind: "supplier-status",
    input: { requestId, supplierId: other, revision: "1", active: true } }), true);
  assert.ok(values.has(`bthwani.merchant.purchase-order.v1.native.device.account.${root}`));
});

test("discrepancy recovery rejects mismatched stock and incomplete reviews", () => {
  const values = new Map();
  const storage = { read: key => values.get(key) ?? null, write: (key, value) => values.set(key, value), clear: key => values.delete(key) };
  const slot = discrepancySlot("account", root, storage);
  const review = { storeId: 1, itemId: 2, stockId: root, shipmentId: other, kind: "review",
    discrepancyId: root, input: { requestId: "33333333-3333-4333-8333-333333333333", decision: "approve", reviewNote: "Checked" } };
  assert.equal(slot.write({ ...review, stockId: other }), false);
  assert.equal(slot.write({ ...review, discrepancyId: "invalid" }), false);
  assert.equal(slot.write({ ...review, input: { ...review.input, reviewNote: "" } }), false);
  assert.equal(slot.write(review), true);
  assert.equal(discrepancySlot("another-account", root, storage).read(), null);
});
