const { test } = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const {
  couponDateAfter,
  couponDateInstant,
  couponScheduleState,
  couponDayAtAden,
  couponEditedInstant,
} = require(
  path.join(
    process.env.BTHWANI_CLIENT_TEST_OUTPUT,
    "apps/merchant/src/features/promotions/coupon-schedule.js",
  ),
);

test("schedule edits preserve original times on unchanged Yemen dates", () => {
  const original = "2028-01-01T23:45:00.000Z";
  assert.equal(couponDayAtAden(original), "2028-01-02");
  assert.equal(couponEditedInstant("2028-01-02", original), original);
  assert.equal(
    couponEditedInstant("2028-01-03", original),
    "2028-01-02T21:00:00.000Z",
  );
  assert.equal(couponEditedInstant("", original), null);
  assert.equal(couponEditedInstant("2028-02-30", original), undefined);
});

test("uses Yemen midnight and validates calendar dates", () => {
  assert.equal(couponDateInstant("2028-02-29"), "2028-02-28T21:00:00.000Z");
  for (const day of ["2027-02-29", "2028-04-31", "2028-2-01", "", "2091-01-01"])
    assert.equal(couponDateInstant(day), null);
  assert.equal(couponDateAfter(7, "2028-12-28"), "2029-01-04");
  assert.equal(couponDateAfter(7, "bad"), null);
});

test("coupon status changes at the exact boundaries and respects manual stopping", () => {
  const coupon = {
    active: true,
    startsAt: "2028-01-01T00:00:00Z",
    expiresAt: "2028-01-02T00:00:00Z",
  };
  const start = Date.parse(coupon.startsAt),
    end = Date.parse(coupon.expiresAt);
  assert.equal(couponScheduleState(coupon, start - 1), "scheduled");
  assert.equal(couponScheduleState(coupon, start), "active");
  assert.equal(couponScheduleState(coupon, end), "expired");
  assert.equal(
    couponScheduleState({ ...coupon, active: false }, end),
    "stopped",
  );
});
