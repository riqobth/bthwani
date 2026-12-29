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
const { catalogueCommandSlot } = await import("./catalogue-command-slot.ts");
const scope = "a".repeat(64);
const requestId = "11111111-1111-4111-8111-111111111111";

function fixture(kind, environment) {
  const values = new Map();
  const storage = {
    read: (key) => values.get(key) ?? null,
    write: (key, value) => values.set(key, value),
    clear: (key) => values.delete(key),
  };
  return {
    slot: catalogueCommandSlot(kind, scope, 7, storage, environment),
    values,
  };
}

test("catalogue slots retain existing web and native keys and reject corrupt data", () => {
  for (const [kind, input, prefix] of [
    [
      "offer",
      {
        requestId,
        variantId: 2,
        unit: "قطعة",
        priceMinor: 100,
        currency: "YER",
        stockQty: 1,
        available: true,
      },
      "shared-catalogue",
    ],
    [
      "proposal",
      {
        requestId,
        scope: "store",
        title: "منتج",
        brand: "",
        label: "قطعة",
        attributes: {},
        gtin: "",
        categoryId: 3,
        content: {nameEn:"Coffee",descriptionAr:"قهوة",descriptionEn:"Local coffee"},
      },
      "catalogue-proposal",
    ],
    [
      "promotion",
      { requestId, variantId: 2, consent: true, revision: "1" },
      "catalogue-promotion",
    ],
    [
      "category",
      { requestId, nameAr: "تصنيف", parentId: null },
      "category-request",
    ],
  ]) {
    for (const environment of [undefined, "abc"]) {
      const { slot, values } = fixture(kind, environment);
      const key = `bthwani.merchant.${prefix}.v1.${environment ? environment + "." : ""}${scope}.7`;
      assert.equal(slot.write(input), true);
      assert.equal(values.get(key), JSON.stringify(input));
      assert.equal(slot.write(input), false);
      slot.remove("22222222-2222-4222-8222-222222222222");
      assert.deepEqual(slot.read(), input);
      slot.remove(requestId);
      values.set(key, "{");
      assert.equal(slot.read(), "unavailable");
      assert.equal(slot.write(input), false);
    }
  }
});

test("catalogue slots reject invalid recovered intent", () => {
  const { slot } = fixture("promotion");
  assert.equal(slot.write({ requestId, variantId: 2, consent: false }), false);
  assert.equal(slot.write({ requestId, variantId: 2, consent: true }), false);
  assert.equal(
    slot.write({
      requestId: "00000000-0000-0000-0000-000000000000",
      variantId: 2,
      consent: true,
    }),
    false,
  );
});
