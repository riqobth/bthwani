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

const { parseOperatorPlatformAnalytics } = await import("./analytics-validation.ts");

const base = {
  days: 7,
  from: "2026-12-21T00:00:00Z",
  until: "2026-12-28T00:00:00Z",
  counts: {
    pending: 1,
    accepted: 0,
    ready: 0,
    completed: 2,
    cancelled: 0,
    rejected: 0,
  },
  completedSales: [{ currency: "YER", orderCount: 2, totalMinor: 1000 }],
  topStores: [
    {
      storeId: 1,
      storeName: "متجر",
      completedOrders: 2,
      currency: "YER",
      totalMinor: 1000,
    },
  ],
  platform: {
    publishedStores: 1,
    pendingStores: 0,
    activeCaptains: 1,
    openSupportCases: 0,
    unsettledOrders: 0,
  },
  demandHeatmap: [
    {
      serviceAreaId: 10,
      cityName: "صنعاء",
      areaName: "السبعين",
      timeSlot: "evening",
      orderCount: 3,
      completedOrders: 2,
    },
  ],
};

test("parseOperatorPlatformAnalytics validates demandHeatmap cells and rejects PII/invalid buckets", () => {
  const parsed = parseOperatorPlatformAnalytics(base, 7);
  assert.equal(parsed.demandHeatmap.length, 1);
  assert.equal(parsed.demandHeatmap[0]?.timeSlot, "evening");

  assert.throws(() =>
    parseOperatorPlatformAnalytics(
      {
        ...base,
        demandHeatmap: [{ ...base.demandHeatmap[0], timeSlot: "midnight" }],
      },
      7,
    ),
  );
  assert.throws(() =>
    parseOperatorPlatformAnalytics(
      {
        ...base,
        demandHeatmap: [{ ...base.demandHeatmap[0], completedOrders: 5 }],
      },
      7,
    ),
  );
  assert.throws(() =>
    parseOperatorPlatformAnalytics(
      {
        ...base,
        demandHeatmap: [
          { ...base.demandHeatmap[0], deliveryAddress: "Leaked PII" },
        ],
      },
      7,
    ),
  );
});
