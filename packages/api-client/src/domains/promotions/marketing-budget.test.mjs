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

const { parseStoreMarketingCampaign } = await import("./marketing.ts");

const base = {
  id: 1,
  storeId: 10,
  couponId: 20,
  title: "حملة الصيف",
  startsAt: "2026-12-28T00:00:00Z",
  endsAt: "2027-01-05T00:00:00Z",
  enabled: true,
  platformOptIn: false,
  featured: false,
  revision: 1,
  spentMinor: 50,
};

test("parseStoreMarketingCampaign accepts valid budget cap and exhausted timestamp", () => {
  const capped = parseStoreMarketingCampaign({
    ...base,
    budgetCapMinor: 100,
    budgetCurrency: "YER",
  });
  assert.equal(capped.budgetCapMinor, 100);
  assert.equal(capped.spentMinor, 50);

  const exhausted = parseStoreMarketingCampaign({
    ...base,
    enabled: false,
    spentMinor: 100,
    budgetCapMinor: 100,
    budgetCurrency: "YER",
    budgetExhaustedAt: "2026-12-28T12:00:00Z",
  });
  assert.equal(exhausted.budgetExhaustedAt, "2026-12-28T12:00:00Z");
});

test("parseStoreMarketingCampaign rejects incomplete or invalid budget fields", () => {
  assert.throws(() => parseStoreMarketingCampaign({ ...base, budgetCapMinor: 100 }));
  assert.throws(() => parseStoreMarketingCampaign({ ...base, budgetCurrency: "YER" }));
  assert.throws(() =>
    parseStoreMarketingCampaign({ ...base, budgetCapMinor: 0, budgetCurrency: "YER" }),
  );
  assert.throws(() =>
    parseStoreMarketingCampaign({ ...base, budgetCapMinor: 100, budgetCurrency: "yer" }),
  );
  assert.throws(() => parseStoreMarketingCampaign({ ...base, spentMinor: -1 }));
});
