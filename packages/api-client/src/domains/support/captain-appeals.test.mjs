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

const { parseCaptainAppeal } = await import("./captain-appeals.ts");

test("parseCaptainAppeal accepts submitted and resolved appeals with preserved original decision", () => {
  const submitted = parseCaptainAppeal({
    id: 1,
    captainPersonId: 960101,
    targetType: "rating",
    targetRef: "delivery:9001",
    originalDecision: "تقييم 2 من 5",
    reason: "التأخير بسبب إغلاق الطريق",
    state: "submitted",
    outcomeNote: null,
    reviewedBy: null,
    reviewedAt: null,
    createdAt: "2026-12-28T18:00:00Z",
    updatedAt: "2026-12-28T18:00:00Z",
  });
  assert.equal(submitted.originalDecision, "تقييم 2 من 5");
  assert.equal(submitted.state, "submitted");

  const overturned = parseCaptainAppeal({
    ...submitted,
    state: "overturned",
    outcomeNote: "تم التحقق وإلغاء الأثر",
    reviewedBy: 960103,
    reviewedAt: "2026-12-28T18:10:00Z",
  });
  assert.equal(overturned.originalDecision, "تقييم 2 من 5");
  assert.equal(overturned.state, "overturned");

  assert.throws(() =>
    parseCaptainAppeal({
      ...submitted,
      state: "overturned",
    }),
  );
});
