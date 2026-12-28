import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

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
const { measuredOfferSlot } = await import("./measured-offer-slot.ts");
const requestId = "11111111-1111-4111-8111-111111111111";

test("measured offers use the API contract and preserve the existing storage key", () => {
  const values = new Map();
  const slot = measuredOfferSlot(
    "account",
    7,
    {
      read: (key) => values.get(key) ?? null,
      write: (key, value) => values.set(key, value),
      clear: (key) => values.delete(key),
    },
    "origin",
  );
  const input = {
    requestId,
    variantId: 2,
    kind: "mass",
    rateMinor: 10,
    currency: "YER",
    availableBase: 1000,
    available: true,
  };
  const create = { action: "create", input };
  assert.equal(slot.write({ ...create, input: { ...input, extra: 1 } }), false);
  assert.equal(slot.write(create), true);
  assert.equal(
    values.get("bthwani.merchant.measured-offer.v1.origin.account.7"),
    JSON.stringify(create),
  );
  assert.equal(slot.write(create), false);
  slot.remove(requestId);
  const zeroRate = {
    action: "update",
    itemId: 3,
    input: {
      requestId,
      revision: "1",
      kind: "mass",
      rateMinor: 0,
      currency: "YER",
      available: false,
    },
  };
  assert.equal(slot.write(zeroRate), false);
  const update = {
    ...zeroRate,
    input: { ...zeroRate.input, rateMinor: 10 },
  };
  assert.equal(slot.write(update), true);
  assert.deepEqual(slot.read(), update);
});
