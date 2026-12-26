# Tasks

- [x] Add scoped campaign storage, lifecycle, public reads and results.
- [x] Add HTTP contracts, handlers and client validation.
- [x] Group navigation and add merchant and operator campaign journeys.
- [x] Show featured campaigns in marketplace discovery and Store presentation.
- [x] Verify permissions, scheduling, revision conflicts, results and browser journeys.

- [x] Verify unconfirmed creation recovery with a lost successful response,
  failed readback and explicit reload. Confirm only one create is sent.

Chrome/API qualification passed 21 harness checks in 39.4 s, including the
lost response and failed readback. Cleanup, live/fast checks and Merchant
Web export passed. Native interaction remains unverified.

Operator featuring recovery was verified with a lost successful response,
failed readback, explicit refresh and a second lost response with successful
readback. No duplicate writes were sent. Chrome/API qualification passed
21 harness checks in 38.1 s. Operator Web export, live/fast and cleanup passed.

- [x] Share public Store and item links, reuse QR and show existing discount data.
- [x] Verify unpublished Store recovery, link contents, product reload and missing items in Chrome.

- [x] Show merchant cost and remaining fixed discount ceiling, and reject
  disabled, depleted and disjoint campaign windows on the server.
- [x] Verify Finance journal matching before and after settlement, refund
  replay, cross-Store denial and Merchant/Operator agreement.
- [x] Review current opted-in marketplace opportunities and show Store stock,
  demand, cancellation and refund guidance without writes.
- [x] Keep platform funding closed under owner decision 05 after evaluation.

- [x] Verify optional campaign link selection through durable checkout and
  distinguish attached links from coupon use in reports.
- [x] Verify posted platform revenue, returning Customers and unsettled orders.
