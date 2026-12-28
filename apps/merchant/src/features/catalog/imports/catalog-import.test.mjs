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

const { canUpdateExistingOffer, offerImportPreferences, parseOfferCSV } =
  await import("./catalog-import.ts");

test("import updates commercial fields without changing stock or sale units", () => {
  const item = { unit: "قطعة", stockQty: 4, priceMinor: 100, currency: "YER", available: true };
  assert.equal(canUpdateExistingOffer({ ...item, priceMinor: 200 }, item), true);
  assert.equal(canUpdateExistingOffer({ ...item, available: false }, item), true);
  assert.equal(canUpdateExistingOffer(item, item), false);
  assert.equal(canUpdateExistingOffer({ ...item, priceMinor: 200, stockQty: 5 }, item), false);
  assert.equal(canUpdateExistingOffer({ ...item, priceMinor: 200, unit: "علبة" }, item), false);
  assert.equal(canUpdateExistingOffer({ ...item, priceMinor: 200, measurement: {} }, item), false);
});

test("column preferences are limited to the account and store", () => {
  const values = new Map();
  const storage = {
    read: key => values.get(key) ?? null,
    write: (key, value) => values.set(key, value),
    clear: key => values.delete(key),
  };
  const table = parseOfferCSV("title,unit,priceMinor,currency,stockQty,available\nTea,unit,100,YER,4,true");
  const preferences = offerImportPreferences(storage, "a".repeat(64), 1);
  preferences.saveMapping(table.headers, table.mapping);
  assert.deepEqual(preferences.mapping(table.headers), table.mapping);
  assert.equal(preferences.mapping(["different"]), null);
  assert.equal(offerImportPreferences(storage, "a".repeat(64), 2).mapping(table.headers), null);
  assert.equal(offerImportPreferences(storage, "b".repeat(64), 1).mapping(table.headers), null);
  preferences.clearMapping();
  assert.equal(preferences.mapping(table.headers), null);
});
