import assert from "node:assert/strict";
import test from "node:test";
import { readBackMerchantStock } from "./merchant-stock-readback.ts";

function fixture({ items, stock, current = () => true } = {}) {
  const state = {
    items: ["old"],
    detail: { storeId: 1, itemId: 2, result: { availableQty: 3 } },
    error: "",
  };
  const options = {
    client: {
      items: items ?? (async () => ["new"]),
      stockDetail: stock ?? (async () => ({ availableQty: 7 })),
    },
    session: {},
    isCurrentScope: current,
    setItems: value => { state.items = value; },
    setStockDetail: value => { state.detail = typeof value === "function" ? value(state.detail) : value; },
    setError: value => { state.error = value; },
  };
  return { state, options };
}

test("a confirmed write refreshes both views", async () => {
  const { state, options } = fixture();
  await readBackMerchantStock(options, 1, 2);
  assert.deepEqual(state.items, ["new"]);
  assert.deepEqual(state.detail.result, { availableQty: 7 });
  assert.equal(state.error, "");
});

test("a failed stock read makes the old balance unavailable", async () => {
  const { state, options } = fixture({ stock: async () => { throw Error("offline"); } });
  await readBackMerchantStock(options, 1, 2);
  assert.deepEqual(state.items, ["new"]);
  assert.equal(state.detail.result, "unavailable");
  assert.match(state.error, /تأكيد العملية/);
});

test("a failed catalogue read removes stale catalogue data", async () => {
  const { state, options } = fixture({ items: async () => { throw Error("offline"); } });
  await readBackMerchantStock(options, 1, 2);
  assert.equal(state.items, null);
  assert.deepEqual(state.detail.result, { availableQty: 7 });
  assert.match(state.error, /تأكيد العملية/);
});

test("a response cannot update a different store or session", async () => {
  let current = true;
  const { state, options } = fixture({
    current: () => current,
    stock: async () => { current = false; return { availableQty: 7 }; },
  });
  await readBackMerchantStock(options, 1, 2);
  assert.deepEqual(state.items, ["old"]);
  assert.deepEqual(state.detail.result, { availableQty: 3 });
  assert.equal(state.error, "");
});

test("closing or changing the stock view is not undone by a late read", async () => {
  const { state, options } = fixture();
  state.detail = { storeId: 1, itemId: 9, result: { availableQty: 1 } };
  await readBackMerchantStock(options, 1, 2);
  assert.equal(state.detail.itemId, 9);
});
