# Consistency and reference decision

The existing Finance availability function returns NULL for both an
unpublished Store and a scheduled currency with no active version. HTTP
maps this to 404 and the Customer sees a generic verification error. Merchant
intake shows Store and offer facts and leaves payment to checkout. The
agreement panel already provides authorized consent and describes its
synthetic status.

Use the existing Finance capture rules and Store authorization. The Store
workspace links to the existing agreement view. Finance retains review and
activation authority. A new writable Store payment flag would duplicate
financial policy and could disagree with the captured terms.

The prior #54 comparison inspected Fleetbase Storefront revision
1b6c0b07a850e8253ec6609632b9af8165a0c3f5, including
server/src/Models/Store.php, StoreHour.php and
server/src/Http/Controllers/StoreHourController.php. Those sources inform
Store and schedule separation. BTHWANI's own Finance agreement authority
owns financial eligibility. No reference code or commercial terms are imported.

The public reason must reveal no agreement details. Store-scoped reasons
require a current grant. An owner can review or consent to an available
version under existing rules. Finance review and scheduling remain separate
protected actions. Real commercial terms and activation require owner
decisions. This proposal changes no orders, rates or approvals.

## Focused implementation evidence

The Finance HTTP handlers reject invalid scope and unexpected projection
values. Both readiness responses use `no-store`. The client checks the
requested Store and currency, rejects unexpected fields and requires unique,
ordered gap currencies. Customer checkout retains the cart and destination
when a gap or failed read blocks confirmation. A retry and the end of a
submission trigger a new read. The Merchant workspace clears scoped agreement
data on denial and links to the existing Finance agreement view.

- `go test ./internal/modules/finance -run 'TestCheckoutReadinessInputs|TestMerchantStoreReadinessProjection' -count=1` passed in 0.61 s.
- The compiled client test `payment-readiness.test.cjs` passed 2 of 2 tests, including denied reads, unexpected fields, scope mismatches, and the maximum valid currency list.
- `pnpm --filter @bthwani/customer --filter @bthwani/merchant --workspace-concurrency=1 typecheck` passed in 3.62 s.
- An isolated 100x mutation run on the compiled readiness validator caught 28 of 30 sampled edits in 4.16 s. The two surviving edits change the discarded left operand of a generated JavaScript comma expression and have no behavioral effect.

The isolated PostgreSQL upgrade and permission checks passed. The bounded
100x SQL mutation run caught 8 of 8 changes. The Customer and Merchant
Web bundles were rebuilt in a frozen isolated snapshot. The combined
HTTP/Chrome run passed 62 checks with verified cleanup. Postman ran the
unscheduled, blocked and recovered phases, each with 8 cases and 32 assertions.
The browser exercised a failed read, agreement review, and subsequent
recovery. The historical order retained its captured terms.

The combined log SHA-256 is
`fca2629660abc249ccfc7b1e8784e134ca6ac324e03476afba0078d1ca0f64c3`.
The log was written over approximately 48.70 seconds. This is the observed
file-write interval, with no independent measurement of the full process.
Evidence and remaining scope were recorded in #54 and #23. Native device
acceptance and actual commercial activation remain unverified.
