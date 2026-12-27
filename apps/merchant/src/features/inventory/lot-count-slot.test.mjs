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
        return next(specifier + ".ts", context);
      throw error;
    }
  },
});
const { lotCountSlot } = await import("./lot-count-slot.ts");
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
  const branchCommand = { ...command, stockId: other };
  assert.equal(slot.write(branchCommand), true);
  assert.deepEqual(slot.read(), branchCommand);
});
