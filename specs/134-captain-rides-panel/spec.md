# Captain rides management panel (#56)

## Scope
Complete the end-to-end Customer → Captain → Operator passenger ride lifecycle in `apps/captain`:
- Add `apps/captain/src/features/mobility/CaptainRidesPanel.tsx` using `client.captainRides` and `client.transitionCaptainRide`:
  - Separates active/assigned rides (`رحلاتي الحالية`) from open ride requests (`طلبات الرحلات المتاحة`).
  - Race-safe actions mapped strictly to the server lifecycle: `accept` → `arrive` → `start` → `complete`.
  - Handles `409` revision conflicts by reloading fresh server state cleanly.
- Add `rides` (`الرحلات`) navigation destination in `CaptainNavigation.tsx` and `CaptainScreen.tsx`.

## Acceptance
- `pnpm run check:fast` passes.
- `role-navigation-browser.cjs` passes against the running local `preview` environment (`BTHWANI_BROWSER_CHANNEL=chrome`).
