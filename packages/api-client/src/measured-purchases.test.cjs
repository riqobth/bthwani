const { test } = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const {
  validMeasuredPurchaseCommand: valid,
  parseMeasuredPurchaseResponse: response,
  parseMeasuredPurchasePage: page,
} = require(
  path.join(
    process.env.BTHWANI_CLIENT_TEST_OUTPUT,
    "packages/api-client/src/operations/measured-purchases.js",
  ),
);
const id = (n) => `00000000-0000-4000-8000-00000000000${n}`;
const common = {
  kind: "mass",
  requestId: id(1),
  stockId: id(2),
  quantity: 100,
};
const create = {
  ...common,
  action: "create",
  supplierId: id(3),
  supplier: "Supplier",
  unitEpoch: "0",
};
const receive = {
  ...common,
  action: "receive",
  orderId: id(4),
  reference: "delivery",
  branchId: id(5),
};
const lot = {
  ...receive,
  action: "receive_lot",
  lotCode: "A",
  expiresOn: null,
};
const cancel = { ...common, action: "cancel", orderId: id(4) };
const reject = {
  ...cancel,
  action: "reject",
  reference: "delivery",
  reason: "damaged",
};
const order = {
  id: id(4),
  requestId: id(1),
  stockId: id(2),
  storeId: 1,
  itemId: 2,
  quantity: 100,
  unit: "غ",
  supplier: "Supplier",
  supplierId: id(3),
};
const receipt = {
  requestId: id(1),
  stockId: id(2),
  storeId: 1,
  itemId: 2,
  quantity: 100,
  unit: "غ",
  reference: "delivery",
  availableBefore: 20,
  availableAfter: 120,
  branchId: id(5),
  locationStockId: id(6),
};
test("purchase commands require exact measured identities and canonical quantities", () => {
  for (const c of [create, receive, lot, cancel, reject])
    assert.equal(valid(c), true);
  for (const c of [
    { ...create, unitEpoch: "01" },
    { ...create, unitEpoch: "9223372036854775808" },
    { ...receive, branchId: undefined },
    { ...lot, expiresOn: "2030-02-30" },
    { ...cancel, quantity: 0 },
    { ...reject, reason: " " },
    { ...create, kind: "area" },
    { ...create, extra: true },
  ])
    assert.equal(valid(c), false);
});
test("purchase readback binds root, location, kind and command identity", () => {
  assert.deepEqual(
    response({ action: "create", receipt: order }, 1, 2, create),
    { action: "create", receipt: order },
  );
  assert.deepEqual(response({ action: "receive", receipt }, 1, 2, receive), {
    action: "receive",
    receipt,
  });
  for (const p of [
    { ...receipt, stockId: id(3) },
    { ...receipt, branchId: id(6) },
    { ...receipt, locationStockId: id(2) },
    { ...receipt, unit: "مل" },
    { ...receipt, availableAfter: 119 },
  ])
    assert.throws(() =>
      response({ action: "receive", receipt: p }, 1, 2, receive),
    );
  assert.throws(() =>
    response(
      { action: "create", receipt: { ...order, supplierId: id(5) } },
      1,
      2,
      create,
    ),
  );
  const orders = {
    view: "orders",
    records: [{ ...order, received: 20, cancelled: 10 }],
  };
  assert.deepEqual(page(orders, 1, 2, "mass", "orders"), orders);
  for (const bad of [
    { ...order, unit: "مل", received: 0, cancelled: 0 },
    { ...order, received: 101, cancelled: 0 },
    { ...order, supplierId: undefined, received: 0, cancelled: 0 },
  ])
    assert.throws(() =>
      page({ view: "orders", records: [bad] }, 1, 2, "mass", "orders"),
    );
});
