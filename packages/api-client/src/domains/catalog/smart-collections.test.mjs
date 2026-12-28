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

const { parseSmartCollection } = await import("./smart-collections.ts");

test("parseSmartCollection validates newest and discounted collections", () => {
  const newest = parseSmartCollection({
    storeId: 10,
    collectionKey: "newest",
    titleAr: "الأحدث",
    items: [
      {
        offer: { id: 101, storeId: 10, title: "زيت زيتون" },
        discount: null,
      },
    ],
  });
  assert.equal(newest.collectionKey, "newest");
  assert.equal(newest.items[0].discount, null);

  const discounted = parseSmartCollection({
    storeId: 10,
    collectionKey: "discounted",
    titleAr: "المخفضة",
    items: [
      {
        offer: { id: 101, storeId: 10, title: "زيت زيتون" },
        discount: {
          campaignId: 7,
          campaignTitle: "عرض الأسبوع",
          code: "SMART10",
          discountType: "percent_bps",
          discountValue: 1000,
          estimatedDiscountMinor: 250,
          estimatedPriceMinor: 2250,
        },
      },
    ],
  });
  assert.equal(discounted.items[0].discount?.estimatedDiscountMinor, 250);

  assert.throws(() =>
    parseSmartCollection({
      storeId: 10,
      collectionKey: "unknown",
      titleAr: "غير صالح",
      items: [],
    }),
  );
});
