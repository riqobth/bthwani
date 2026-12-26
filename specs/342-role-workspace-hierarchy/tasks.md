# Tasks

- [x] Review the existing screens, role contracts and reference source.
- [x] Implement the shared accessible search presentation and Customer flow.
- [x] Prioritize Merchant orders and Captain missions using existing reads.
- [x] Prioritize Operator work and preserve explicit queue selection.
- [x] Verify the four rendered journeys at 320 and 1200 pixels.
- [x] Record the outcome and remaining acceptance in [#29](https://github.com/riqobth/bthwani/issues/29#issuecomment-8079872822).
- [x] Verify the settlement queue remains usable while an unrelated metric is loading.
- [x] Verify the compact Store review queue remains usable while settlement
  data is delayed.
- [x] Open exact Marketplace product details, retain results on return, and
  verify stale replies, retry and empty-page recovery in Customer Chrome with
  [controlled API responses](../../tests/journeys/offer-search/marketplace-browser.cjs).
- [x] Preserve live announcement roles for banners containing actions and text.
  Verify the Customer search failure and Merchant inventory recovery in Chrome.
- [x] Offer an immediate retry for a failed shared account read. Customer
  Chrome verifies retry, a subsequent signed-out response, and continued
  public browsing. Captain uses the same read control.

The browser test uses the real Web applications with synthetic, read-only
responses. It checks Customer search, barcode failure and retry, and filters.
It checks Merchant summary recovery and direct pending-order navigation,
Captain task placement, and Operator queue selection and store navigation.
It also checks horizontal overflow. The narrow run requests a dark browser
color scheme. Native rendering, screen readers and device performance remain
unverified. Run `tests/journeys/premium-workspaces/browser.cjs` with the four
loopback origins as a JSON array on standard input in role order.

`pnpm run check:live`, `pnpm run check:fast` and all four application type
checks passed for the local candidate. Browser search checks also passed at
320, 430 and 1200 pixels for Customer, Merchant and Captain.

Isolated runtime browser qualification passed public barcode search with 106
checks and measured quantities and return recovery with 52 checks.
