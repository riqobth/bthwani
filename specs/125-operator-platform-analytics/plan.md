# Plan

Reuse the authorized Store review projection for a published Store directory,
filtering the owning view to the published stage. The Store availability
initialization trigger preserves the direct publication invariant. Keep
marketplace consent separate. Reuse the existing Captain, support and Finance
read models for their contextual actions.

The Fleetbase Storefront analytics comparison at
`6d9ab8f91d26e007c7773f99b560737dd6a476f3` remains applicable. Its Store
analytics informs navigation, while BTHWANI retains its own permissions and
domain projections. No upstream code is imported.

Verify the API contract, authorization, direct-only publication, filtered
navigation, and return to analytics in an isolated Operator browser.
