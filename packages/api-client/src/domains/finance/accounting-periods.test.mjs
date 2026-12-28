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

const {
  parseAccountingPeriod,
  parsePeriodAdjustment,
  validLockAccountingPeriodInput,
  validPostPeriodAdjustmentInput,
} = await import("./accounting-periods.ts");

const req = "00000000-0000-4000-8000-000000000001";

test("validates accounting period lock inputs and responses", () => {
  assert.equal(
    validLockAccountingPeriodInput({
      requestId: req,
      periodKey: "2026-11",
      startsAt: "2026-11-01T00:00:00Z",
      endsAt: "2026-12-01T00:00:00Z",
      lockNote: "إقفال شهر نوفمبر",
    }),
    true,
  );
  assert.equal(
    validLockAccountingPeriodInput({
      requestId: req,
      periodKey: "2026-13",
      startsAt: "2026-11-01T00:00:00Z",
      endsAt: "2026-12-01T00:00:00Z",
      lockNote: "خطأ",
    }),
    false,
  );
  const parsed = parseAccountingPeriod({
    id: 1,
    periodKey: "2026-11",
    startsAt: "2026-11-01T00:00:00Z",
    endsAt: "2026-12-01T00:00:00Z",
    status: "closed",
    lockedBy: "10",
    lockedAt: "2026-12-02T00:00:00Z",
    lockNote: "إقفال شهر نوفمبر",
    requestId: req,
  });
  assert.equal(parsed.status, "closed");
});

test("validates period adjustments and rejects identical accounts", () => {
  assert.equal(
    validPostPeriodAdjustmentInput({
      requestId: req,
      originalEntryId: 10,
      debitAccountId: 1,
      creditAccountId: 2,
      amountMinor: 500,
      reason: "تصحيح قيد تسوية",
    }),
    true,
  );
  assert.equal(
    validPostPeriodAdjustmentInput({
      requestId: req,
      originalEntryId: 10,
      debitAccountId: 2,
      creditAccountId: 2,
      amountMinor: 500,
      reason: "خطأ",
    }),
    false,
  );
  const parsed = parsePeriodAdjustment({
    id: 1,
    requestId: req,
    entryId: 25,
    originalEntryId: 10,
    closedPeriodId: 1,
    debitAccountId: 1,
    creditAccountId: 2,
    currency: "YER",
    amountMinor: 500,
    reason: "تصحيح قيد تسوية",
    postedBy: "10",
    postedAt: "2026-12-28T17:00:00Z",
  });
  assert.equal(parsed.entryId, 25);
});
