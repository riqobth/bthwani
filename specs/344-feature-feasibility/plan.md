# Plan

## Ownership and reference decision

The existing product audit admits delivery subscriptions and prize wheels for
feasibility only. It leaves classifieds future and paid intelligence subject to
privacy and cost approval. See [PRODUCT](../../docs/PRODUCT.md),
[the owner audit](../../docs/BTHWANI-PRODUCT-AUDIT.ar.md) and
[#60](https://github.com/riqobth/bthwani/issues/60). Delivery, promotions and
finance remain with their existing owners, including
[#57](https://github.com/riqobth/bthwani/issues/57) and
[#58](https://github.com/riqobth/bthwani/issues/58).

Reuse the Operator Ant Design workspace and BTHWANI RTL theme. The current
promotion, finance and discovery owners already calculate their own live
results. Fleetbase Storefront's analytics attention at
`574e06c441e97072e30fcb30eea55416fb140de1` provides a scoped read pattern.
It does not establish a subscription, prize or classified lifecycle for this
product. No upstream code or assets are imported.

Keep this evaluation entirely in memory and clearly marked synthetic. Do not
introduce another financial ledger, model integration or public listing store.
The prototypes cannot authorize business effects. A future product implementation
must place its rules and persistence with the appropriate backend owner.

Expose the delivery study as a dedicated Operator marketing destination.
The dashboard and marketing overview link to that destination. The Customer
subscription page and the Merchant marketing tab explain the current
unavailable state. Captain workflows continue to show task information without
subscription management. The delivery study remains in local component state.

## Implementation

- Add bounded, deterministic calculations and transitions in
  `apps/operator/src/features/feasibility/feasibility.ts`.
- Compose accessible Operator controls in
  `apps/operator/src/features/feasibility/FeatureFeasibilityPanel.tsx` and
  expose the workspace through the existing navigation.
- Test calculation boundaries, duplicate participation, moderation, expiry,
  unknown usage, conflicting retries and emergency stop.
- Exercise the real Operator Web application with synthetic shell responses,
  checking compact layout and absence of writes.

## Review and limits

The synthetic API stores study plans and subscriptions in memory and resets
them on restart. It authenticates reads and writes and serializes updates.
The local API already requires explicit synthetic mode. No payment, real
renewal, order pricing or delivery entitlement is affected. Real providers,
durable persistence, commercial approval and activation remain separate.
Design review was performed in the current context. Fresh-context reviewers
were unavailable under the host delegation restriction. No independent review
is claimed.
