# Plan

## Reference decision

The current Customer filter searches only the displayed page. The existing
Commerce order snapshots and scoped page read own the data and authorization.
Adapt the scoped query principle used in the earlier Fleetbase Storefront
attention comparison at `574e06c441e97072e30fcb30eea55416fb140de1`,
`server/src/Http/Controllers/AnalyticsController.php::attention`.
Order history has its own matching and access rules. No upstream code is imported.

## Implementation

1. Extend the existing Customer page with a bounded optional search.
2. Apply matching to owned order snapshots before selecting the page.
3. Replace page-only filtering with debounced server search, resetting cursors.
4. Verify authorization, Arabic matching, pagination and the real Web journey.

Load the order workspace through the existing verified-account path used by
independent Customer services. `CustomerOrders` owns the order page and its
recovery. A wallet or checkout read does not decide whether order history can
load. On return to Store or basket, require a verified checkout attempt read
before enabling a signed-in checkout.
