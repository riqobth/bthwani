# Plan

Reuse BTHWANI's inspection, attestation, captured terms and linked reversal from
240. Fleetbase Ledger at `a2621691315e45a962f794b2939fea5ef6900d65`
uses linked processed refunds in
`server/src/Listeners/HandleProcessedRefund.php`. Adapt the compensating
journal approach without importing AGPL source. The existing full refund cannot
represent a partial quantity. Keep the original settlement as the source of
funding and apply the explicitly synthetic proportional allocation.

Implement the Finance transaction and shared request fencing, then publish
OpenAPI and generated clients. Reuse the existing role views with quantity
confirmation and durable recovery. Verify SQL, HTTP, browser and migration
behavior, including the full refund path.
