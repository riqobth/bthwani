# Spec 143 — Multi-Service Customer Home Hub & Captain Mission Visual Craft

**Owner:** Issue #29 (Reference-driven premium Arabic-first design system and UI/UX across four apps)
**Branch:** `codex/post87-receipt-integrity`

## Problem
1. Customer already supports Parcels (`/?parcels=1`) and Rides (`/?rides=1`), yet the primary Home screen (`MarketplaceResults.tsx`) exposes no visible entry points for either service.
2. Captain's primary mission screen (`CaptainScreen.tsx` & `Mission.tsx`) still renders flat bordered containers without a KPI summary strip (`MetricTile`) or elevated `Card` hierarchy distinguishing active custody missions from pending offers.

## Scope
- `apps/customer/src/features/discovery/MarketplaceResults.tsx`:
  - Add a responsive **«خدمات بثواني»** hub below the hero banner (when `!browseOnly`) with 3 semantic service cards:
    - المتاجر والطلبات (`shopping-bag`) → `browse=1`
    - توصيل الطرود (`package`) → `parcels=1`
    - نقل الركاب (`map`) → `rides=1`
  - Add subtle `elevation.card` depth to store cards in the marketplace grid while preserving `testID`, badges, and Arabic copy.
- `apps/captain/src/features/delivery/CaptainScreen.tsx`:
  - Add a `MetricTile` KPI strip at the top of `Dispatch` showing active missions, available offers, and remaining availability window minutes.
  - Wrap the empty active-mission guide in `Card`.
- `apps/captain/src/features/delivery/Mission.tsx`:
  - Upgrade the mission card container to `Card` (`elevated={stage !== 'offered'}`).

## Acceptance Criteria
1. `pnpm run check:fast` passes with zero Biome lint or typecheck errors.
2. Live Playwright check confirms Customer Home displays «خدمات بثواني» and navigates cleanly to `/?parcels=1` and `/?rides=1` with 0 console/page errors.
3. Live Playwright check confirms Captain mission board renders cleanly with `dir=rtl` and 0 console/page errors.
