# Customer fulfillment explanations

A Customer browsing a published Store can see whether pickup is configured,
which delivery sources are offered, and why delivery is unavailable when
disabled or lacking active service areas. The Store remains browsable while
intake is paused or outside working hours. Checkout uses the same delivery
source choices and continues to validate the current rules on commitment.

While a Store remains open, the Customer receives current availability on
foreground and at 30-second intervals. Checkout waits for an in-flight check.
An unavailable read removes the stale Store view and offers a retry without
discarding the saved cart. A later response cannot replace a newer result.

Reuse the published Store projection and existing discovery predicates.
The Fleetbase Storefront comparison for #54 remains applicable. No external
code is imported.
