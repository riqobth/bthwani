# Spec 147 — Secondary Screens Visual Upgrade & Expo Router Route Unification

**Status:** Draft (Cycle 7)
**Issues:** #29 (Design system & cross-app UI/UX)

## Goal
1. Unify Expo Router path-based routes across Customer, Captain, and Merchant while keeping 100% backward compatibility with existing query-parameter deep links (`/?orders=1`, `/?page=cod`, `/?section=orders`, `/store/[id]`).
2. Upgrade high-traffic secondary panels across Customer and Merchant to adopt shared semantic `Card`, `Badge`, and `MetricTile` primitives from `@bthwani/ui-expo/components`.

## Route Mapping (backward-compatible)
- **Customer** (`apps/customer/src/app/`): `/orders`, `/cart`, `/account`, `/parcels`, `/rides`, `/support` (+ existing `/`, `/store/[id]`). `CustomerHome` remains mounted in `_layout.tsx` and resolves active view from `usePathname()` or query params.
- **Captain** (`apps/captain/src/app/`): `/rides`, `/parcels`, `/cod`, `/history`, `/vehicle`, `/account` (+ existing `/`). `CaptainScreen` reads `usePathname()` alongside `useGlobalSearchParams<{page?:string}>()`.
- **Merchant** (`apps/merchant/src/app/`): `/orders`, `/catalog`, `/store`, `/promotions`, `/finance`, `/staff`, `/captains` (+ existing `/`). `MerchantWorkspace` reads `usePathname()` alongside `useGlobalSearchParams()`.

## Secondary Panel Upgrades
- Customer: `AddressesPanel.tsx`, `FavoriteStores.tsx`, `CustomerOrders.tsx`, `CustomerSupportPage.tsx`
- Merchant: `FinancePanel.tsx`, `CouponsPanel.tsx`, `CaptainsPanel.tsx`, `StoreStaffPanel.tsx`

## Verification
- `pnpm run check:fast` (Biome lint on changed files, Docs & tools, Workspace guard, Client & theme tests, Nx affected typecheck).
