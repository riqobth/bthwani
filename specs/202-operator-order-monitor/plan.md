# Plan

Add a minimal Commerce-owned read projection of order and Fulfillment status. Expose it through the existing Operator authorization gate and a bounded OpenAPI contract. Generate bindings and use the shared API client in a new Operator workspace. Show the existing payment status read projection and keep settlement actions in Finance.

A generic assignment endpoint would bypass the approved source-specific lifecycle and COD reservations. Defer manual assignment until the global shopping owner provides received-order evidence and eligibility. Do not expose delivery addresses or customer identifiers in the list.

## Alternatives and risks

- Read Fulfillment's canonical progress through its narrow projection. Reading delivery tables directly duplicates expiry and withdrawal rules.
- Use an ID cursor instead of offsets to avoid shifting pages when new orders arrive. Existing orders can still change between requests. Refresh reads current state and details retain the selected snapshot.
- Limit the projection to operational references. Exclude identity, addresses, codes and messages. Keep assignment and financial writes with their owners.
- Verify against a disposable database and the Operator browser journey. Check authorization, expired offers, filtered results, paging and failed reads.
- Status and delivery-stage indexes support filtered reads. A sparse stage filter can still require scanning many orders, particularly for unassigned deliveries. Monitor query plans and latency with production-sized synthetic data before rollout. The page limit bounds the response, not the database work.
- Payment status currently reuses the customer order read projection. If a customer identity link is absent, the optional payment status is unavailable. A shared Commerce payment projection independent of identity remains a follow-up.

## Refreshing an open detail

Reuse the exact-order monitor filter and existing detail context reads. Invalidate a pending detail read when the drawer closes or the selected order changes. On failure retain the labelled previous snapshot and hide links to operational workspaces. On success reload the associated context. Refresh the list when closing a drawer after any refresh attempt.

The browser journey covers failed reads, successful retry, reopening the list and a delayed response arriving after the drawer closes. No new write authority or customer data is required.

## Quick order filters

Use the existing status and delivery-stage query parameters for three shortcuts. A stage filter applies to delivery orders only. Reset the cursor when changing filters, keep the form synchronized with the URL and leave all mutations with their existing owners. Verify each query and clearing in the Operator browser.

## Overview shortcuts

The Operator overview links to the existing pending acceptance, unassigned
delivery and expired offer filters. These links perform navigation only.
The route helper test covers the pending and unassigned query parameters.
