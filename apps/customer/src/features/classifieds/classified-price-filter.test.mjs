import assert from "node:assert/strict";
import test from "node:test";
import { parseMoneyInput } from "../../../../../packages/api-client/src/domains/finance/money-display.ts";
import { parseClassifiedPriceFilters } from "./classified-price-filter.ts";

const parse = (draft) => parseClassifiedPriceFilters(draft, parseMoneyInput);

test("leaves price filtering inactive when both bounds are blank", () => {
  assert.deepEqual(
    parse({ minimum: "", maximum: "  ", currency: "YER" }),
    { filters: {} },
  );
});

test("parses both bounds in the selected currency without float rounding", () => {
  assert.deepEqual(
    parse({ minimum: "12.34", maximum: "20", currency: "usd" }),
    { filters: { minPrice: 1234, maxPrice: 2000, currency: "USD" } },
  );
});

test("parses zero-decimal currencies and localized digits", () => {
  assert.deepEqual(
    parse({ minimum: "١٢", maximum: "", currency: "JPY" }),
    { filters: { minPrice: 12, currency: "JPY" } },
  );
});

test("rejects unsupported currency precision and malformed currency codes", () => {
  assert.match(
    parse({ minimum: "1.2", maximum: "", currency: "JPY" }).error,
    /نطاقًا سعريًا صالحًا/,
  );
  assert.match(
    parse({ minimum: "1", maximum: "", currency: "US" }).error,
    /رمز عملة/,
  );
});

test("rejects reversed ranges", () => {
  assert.match(
    parse({ minimum: "21", maximum: "20", currency: "YER" }).error,
    /الحد الأدنى/,
  );
});
