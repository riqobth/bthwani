import assert from "node:assert/strict";
import test from "node:test";
import { createCommandSlot } from "./command-slot.ts";

function fixture(overrides = {}) {
  const values = new Map();
  const storage = {
    read: (key) => values.get(key) ?? null,
    write: (key, value) => {
      values.set(key, value);
    },
    clear: (key) => {
      values.delete(key);
    },
    ...overrides,
  };
  const slot = createCommandSlot({
    prefix: "test.",
    scope: "account",
    entityKey: "stock",
    storage,
    validate: (value) => !!value && typeof value.id === "string",
    requestId: (value) => value.id,
  });
  return { slot, values };
}

test("an unresolved command cannot be overwritten by another command", () => {
  const { slot } = fixture();
  assert.equal(slot.write({ id: "first" }), true);
  assert.equal(slot.write({ id: "second" }), false);
  slot.remove("second");
  assert.deepEqual(slot.read(), { id: "first" });
  slot.remove("first");
  assert.equal(slot.read(), null);
  assert.equal(slot.write({ id: "second" }), true);
});

test("corrupt stored commands remain blocked until explicitly recovered", () => {
  const { slot, values } = fixture();
  values.set("test.account.stock", "");
  assert.equal(slot.read(), "unavailable");
  assert.equal(slot.write({ id: "new" }), false);
  values.set("test.account.stock", "{");
  assert.equal(slot.read(), "unavailable");
  assert.equal(slot.write({ id: "new" }), false);
});

test("a command is not admitted when storage cannot confirm its write", () => {
  const { slot } = fixture({ write: () => {} });
  assert.equal(slot.write({ id: "first" }), false);
});
