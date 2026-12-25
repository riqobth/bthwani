# Policy readback freshness plan

## Ownership

Finance owns commission writes and Appearance owns publication. Policies reads their existing authorized endpoints and links to their editors. No new data model or write path is introduced.

## Implementation

1. Bind each readback to the active Policies workspace and revalidate on return, explicit refresh, focus and visibility.
2. Fence earlier responses and clear each previous value while loading or on failure. Preserve the selected Store if it remains available.
3. Verify both owner handoffs, a delayed response across navigation, and independent failure and retry in the Operator browser against the local API.

## Verification

Run the focused policy journey, Operator Web build, live and fast checks. Reuse the existing policy ownership comparison and acceptance in issue #85.
