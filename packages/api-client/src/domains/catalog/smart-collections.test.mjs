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
        entry: { kind: "fixed", offer: { id: 101, storeId: 10, title: "زيت زيتون", unit: "عبوة", priceMinor: 2500, currency: "USD", centralPickup: true, pickupBranchIds: [] } },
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
        entry: { kind: "fixed", offer: { id: 101, storeId: 10, title: "زيت زيتون", unit: "عبوة", priceMinor: 2500, currency: "USD", centralPickup: true, pickupBranchIds: [] } },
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

test("smart collections validate measured entries, store scope and uniqueness", () => {
  const offer = { storeId: 10, itemId: 102, title: "أرز", kind: "mass", baseUnit: "غ",
    basisBase: 1000, rateMinor: 200, currency: "USD", revision: "1", centralPickup: true, pickupBranchIds: [] };
  const entry = { kind: "measured", offer };
  const response = { storeId: 10, collectionKey: "newest", titleAr: "الأحدث", items: [{ entry, discount: null }] };
  assert.deepEqual(parseSmartCollection(response).items[0].entry, entry);
  assert.throws(() => parseSmartCollection({ ...response, storeId: 11 }));
  assert.throws(() => parseSmartCollection({ ...response, items: [...response.items, ...response.items] }));
  assert.throws(() => parseSmartCollection({ ...response, items: [{ entry: { ...entry, kind: "fixed" }, discount: null }] }));
});
