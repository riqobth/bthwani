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

For the embedded isolation correction, use the existing `isEmbeddedAppearancePreview` boundary at the Merchant and Captain root layouts: select the synthetic experience or the normal Expo router stack, never both. Reuse the existing Customer and Operator entry points. The isolated browser qualification loads each actual Web bundle in an embedded fixture and verifies local interactions and absence of login or mutation traffic; preserve ordinary authenticated journey checks. The shared appearance-message parser and listener checks verify source/origin rejection and cleanup. No API, migration, native dependency or production configuration change is needed.

## Store section ordering
Extend the existing appearance value with an optional permutation of campaigns and bundles. Keep legacy values valid. Validate at the database and HTTP boundaries, render the same order in Customer and synthetic previews, and use accessible move buttons in both editors. Verify publication, conflict and restoration with the existing appearance journey.

## Merchant catalogue preview refinement

The Store appearance editor loads the Merchant's available offers through the
existing authorized catalogue read. The preview uses the Customer product
cards and responsive grid, with per-offer local quantities, favorites, search
and image reads. The preview does not reserve stock or write orders. A failed
catalogue read can be retried without replacing the appearance draft. The
preview still uses illustrative campaign and bundle sections and does not
represent the complete live Store checkout.

## Published Store section preview

The Merchant Store preview reads the published campaign and bundle sections
through the existing public contracts. Campaign terms are refreshed on opening.
Bundle additions affect the preview basket only, with stock and price checks
against the loaded catalogue. Empty sections show a labeled illustrative
sample. A failed section read exposes retry without changing the draft.

A synthetic Chrome component preview verified rendered sections, campaign terms
and simulated bundle feedback using an isolated temporary route. The full
authenticated editor and publication journey still requires its existing
Store appearance qualification environment.

## Merchant draft recovery

After a failed or uncertain save, reload the current revision before any
further write. Retain the local draft while the editor remains mounted.
If the current revision differs, offer explicit local restoration or
discard. Restoration requires a separate save against the current revision.
A matching readback needs no additional write. A failed reload retains the
recovery candidate for another attempt.

A synthetic Chrome component run verified conflict, current revision
readback, explicit restore and save. The authenticated publication and
restore journey remains separately qualified.

The Operator Store editor uses the same appearance comparison and recovery
behavior. Its editor is bound to the verified Operator account and Store.
Publishing, returning and restoring require resolving local edits first.
Synthetic Chrome component runs verified conflict, restore and save for both
renderers. The client suite passed 255 tests, including appearance comparison.

## Global Store editor and application draft recovery

Expose the existing Store defaults contract in the Operator appearance
workspace. The editor previews a synthetic Store, supports bounded section
ordering and requires confirmation for global publication and restoration.
Explain publication precedence before the operator confirms. Use the
verified Operator scope and revisioned readback.

Application appearance drafts use the same explicit conflict recovery
pattern. Publication and restoration remain disabled while local edits are
unresolved. Synthetic Chrome component runs verified application recovery and
global Store draft editing, ordering and publication confirmation. A second
synthetic Chrome run verified conflict recovery, two publications and restoration. The full
authenticated publication and restoration journey remains a separate
acceptance requirement.
