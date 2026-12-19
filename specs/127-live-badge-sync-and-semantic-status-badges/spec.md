# Live support badge sync, analytics Store deep links, and semantic status badges

## Scope
- **Operator (`#60`, `#59`, `#29`)**:
  - Refresh the live open support case badge count in `useOperatorSession` when a support case is resolved in `SupportPanel` (`onSupportChanged`).
  - Add a `مراجعة المتجر` deep-link action on each row of the `أعلى المتاجر نشاطًا` table in `PlatformAnalyticsPanel` routing to `#/stores/{storeId}`.
- **Captain (`#55`, `#29`)**:
  - Render semantic `Badge` status tags on `Mission` cards mapped cleanly by delivery stage.
- **Customer (`#29`)**:
  - Render semantic `Badge` status tags on `CustomerOrderSummary` mapped cleanly by order/delivery status.
- **Merchant (`#29`)**:
  - Upgrade `MerchantOverview` empty order list to `EmptyState` with a `clipboard` icon and add semantic `Badge` status tags to recent order rows.

## Acceptance
- All existing accessible labels, roles, `testID` contracts, and Arabic text remain preserved.
- `pnpm run check:fast` and `pnpm --filter @bthwani/operator run build:web` pass.
- Focused Playwright checks (`operator-navigation-browser.cjs`, `role-navigation-browser.cjs`, `merchant-activity-browser.cjs`) pass against the running local `preview` environment.
