import assert from "node:assert/strict";
import test from "node:test";
import {
  GENTLE_PROMO_COOLDOWN_MS,
  dismissGentlePromo,
  markGentlePromoShown,
  pickGentlePromo,
  resetGentlePromoMemory,
  shouldShowGentlePromo,
} from "./gentle-promo-state.ts";

test("gentle promo respects expiry and dismissal cooldown", () => {
  resetGentlePromoMemory();
  const now = Date.parse("2026-12-28T18:00:00Z");
  const expired = { id: 1, endsAt: "2026-12-28T17:59:59Z" };
  const active = { id: 2, endsAt: "2026-12-30T18:00:00Z" };

  assert.equal(shouldShowGentlePromo(expired, now), false);
  assert.equal(shouldShowGentlePromo(active, now), true);
  assert.equal(pickGentlePromo([expired, active], now)?.id, 2);

  dismissGentlePromo(active.id, now);
  assert.equal(shouldShowGentlePromo(active, now + 1000), false);
  assert.equal(shouldShowGentlePromo(active, now + GENTLE_PROMO_COOLDOWN_MS + 1), true);
});

test("a shown popup suppresses other campaigns and remounts during the cooldown", () => {
  resetGentlePromoMemory();
  const now = Date.parse("2026-12-28T18:00:00Z");
  const campaigns = [
    { id: 1, endsAt: "2026-12-31T18:00:00Z" },
    { id: 2, endsAt: "2026-12-31T18:00:00Z" },
  ];
  assert.equal(pickGentlePromo(campaigns, now)?.id, 1);
  markGentlePromoShown(now);
  dismissGentlePromo(1, now);
  assert.equal(pickGentlePromo(campaigns, now + 1000), null);
  assert.equal(pickGentlePromo(campaigns, now + GENTLE_PROMO_COOLDOWN_MS + 1)?.id, 1);
});
