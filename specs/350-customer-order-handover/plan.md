# Plan

Reuse the Commerce owned order projection and the existing Customer order
history controls. Extend the bounded page query with an optional handover
method. Keep the unfiltered fast path and apply the method before the limit
when filtering or searching. Preserve historical orders with no method in
the default view.

The [market audit](../../docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md)
records the observed filters. The [existing search plan](../339-customer-order-history-search/plan.md)
records the Fleetbase reference and the ownership boundary. No competitor
code or data is imported.

Regenerate the OpenAPI and SQLC clients. Verify combined filters and ownership
with the isolated order-history journey and browser. No schema migration is
needed.
