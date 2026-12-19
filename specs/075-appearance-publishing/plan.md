# Plan

## Ownership
Use the appearance module for application policy and personal preferences. Keep Store review and publication with merchants. Use the shared semantic tokens and existing renderers.

## Data and recovery
Use forward migrations and revision checks. Preserve publication history. Global and individual Store publications share a precedence rule recorded in Architecture.

## Verification
Exercise database permissions, revision conflicts, public readback, client validation and browser journeys. Verify migration upgrade and preserve device evidence separately.

Use the existing shared ThemeProvider system mode for Customer and Captain Web instead of forcing light at the app entry point. This follows the official [Expo color-theme guidance](https://docs.expo.dev/develop/user-interface/color-themes/) without a new renderer or dependency. Native system appearance follows a separate configuration and device qualification path.

Extract a single Operator `AccentField` component for all three Appearance Editor tabs (`applications`, `all-stores`, `store`) using the canonical `defaultApplicationAccent` token and Ant Design controls, and forward `onUnauthorized`/`onForbidden` callbacks from `OperatorPanels` into each tab editor. Keep existing API contracts, precedence rules, and confirmation messages stable while extending `tests/journeys/application-appearance/browser.cjs` for preset selection, unsaved-draft gating, restore-selector reset, and 401 session handling.

Promote `appearanceAccentPresets` into `packages/design-tokens/src/application-appearance.ts` with contrast tests in `tokens.test.cjs`, and reuse it across Operator `AccentField` and Merchant `AccentPresets` (`StoreAppearanceEditor` and `PersonalAppearanceEditor`). Extend `tests/journeys/store-appearance/browser.cjs` to exercise Merchant preset selection, unsaved-draft submit gating, and personal contrast validation.
