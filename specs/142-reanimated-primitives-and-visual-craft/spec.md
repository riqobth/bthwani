# Spec 142 — Native Reanimated Primitives & Visual Craft

**Owner:** Issue #29 (Reference-driven premium Arabic-first design system and UI/UX across four apps)
**Branch:** `codex/post87-receipt-integrity`

## Problem
`react-native-reanimated` 4.7.1 is installed in Customer, Merchant, and Captain, yet has 0 usages. `Skeleton`/`SkeletonCard` render static gray blocks, `Button` lacks tactile UI-thread press-scale feedback, and cards across the Expo apps use identical flat bordered rectangles without depth hierarchy or compact KPI tiles.

## Scope & Architecture
Follow the canonical `packages/design-tokens` single source of truth, Expo Animation guidance (UI-thread `transform` and `opacity` only, mandatory reduced-motion degradation), and Biome `noReactNativeRawText`.

### Design Tokens (`packages/design-tokens`)
- Add semantic `elevation` tokens (`none`, `card`, `raised`, `floating`) calibrated for warm commerce surfaces in `metrics.ts` and export from `index.ts`.
- Verify elevation scale progression in `tokens.test.cjs`.

### Shared Expo Primitives (`packages/ui-expo`)
- Declare `"react-native-reanimated": "4.7.1"` in `packages/ui-expo/package.json` matching the workspace-pinned version.
- Upgrade `components.tsx`:
  - `Skeleton`: smooth opacity pulse (`0.45` ↔ `1.0`, `1100ms` ease-in-out loop via `useSharedValue`, `withRepeat`, `withTiming`, `useAnimatedStyle`); static `opacity: 0.75` when `useReducedMotion()` is enabled.
  - `Button`: UI-thread press scale (`0.98` on press-in, `1.0` on press-out, `110ms` timing, skipped when `disabled` or `useReducedMotion()`), plus subtle `elevation.card` on enabled `variant="primary"`.
  - `Card`: semantic elevated surface (`elevated?`, `padding?`, `gap?`, `testID?`) using `surface`/`elevated`, `border`, `radii.card`, and theme-aware depth.
  - `MetricTile`: compact KPI summary tile (`label`, `value`, `tone?`, `hint?`) for operational dashboards and status strips.

### App Adoption
- `apps/captain/src/features/logistics/CaptainParcelsPanel.tsx` & `apps/captain/src/features/mobility/CaptainRidesPanel.tsx`: KPI summary strip (`MetricTile`) + `Card` sections.
- `apps/customer/src/features/logistics/ParcelsPanel.tsx` & `apps/customer/src/features/mobility/RidesPanel.tsx`: elevated `Card` surfaces.
- `apps/merchant/src/features/dashboard/MerchantOverview.tsx`: `Card` + `MetricTile` hierarchy preserving existing roles/labels/selectors.
- `apps/operator/src/features/dashboard/OperationsOverview.tsx`: crisp Ant Design card hierarchy aligned with `packages/design-tokens`.

## Acceptance Criteria
1. `pnpm run check:workspace`, `pnpm run check:fast`, and `pnpm run typecheck` pass.
2. Live rendered Web checks on `customer`, `merchant`, `captain`, and `operator` show zero runtime/console errors (confirming Reanimated runs cleanly on Expo Web/Metro) and clean Arabic RTL layout.
3. Reduced-motion code path degrades `Skeleton` and `Button` cleanly without animation loops.
