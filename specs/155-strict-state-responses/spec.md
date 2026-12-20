# Strict Store state responses

Customer review status, Operator moderation and Store appearance editors
consume only declared string states. Reject malformed responses with the
existing service error before rendering or acting on them.

Validate the shared client response boundaries in
`operations/store-reviews.ts` and `operations/store-appearance.ts`. Preserve
valid states and existing request behavior. No persistence or HTTP contract
changes are required.

Client regression tests exercise the actual operations with array-valued
states. The review and appearance cases fail before their respective fixes.
The client suite and affected type checks pass after the changes.
