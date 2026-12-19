# Operator URL routing and shared loading skeletons

## Scope
- **Operator URL routing**: Wrap `@bthwani/operator` in `react-router` `HashRouter` so section navigation (`#/<section>`) and support-case deep links (`#/support/<caseId>`) survive page reloads and support browser Back/Forward without colliding with API paths (`/stores`, `/orders`, `/operator/*`) or the local/qualification gateway's `/` entry rule.
- **Operator live queue badge**: Display the pending Store-submission count badge beside `مراجعة المتاجر` in the sidebar when submissions are queued, wrapped in `aria-hidden="true"` so the menuitem accessible name remains exact.
- **Shared Expo `Skeleton` primitive**: Export `Skeleton` from `@bthwani/ui-expo/components` backed by `@bthwani/design-tokens` (`skeleton` color and `radii`), hidden from assistive technologies and always paired with a `role="status"` loading label. Adopt it in Customer order history loading and Merchant Store performance loading.

## Acceptance
- Navigating to an Operator section updates `window.location.hash`; reloading keeps the same section heading; browser Back returns to the previous section.
- Invalid or unknown hash routes fall back safely to `overview` without crashing or exposing unauthorized data.
- `pnpm run check:fast`, `pnpm --filter @bthwani/operator run build:web`, and affected Playwright browser journeys pass against the running local `preview` environment.
