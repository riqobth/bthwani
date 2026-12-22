# Implementation readiness review

Three fresh-context EGM reviews covered readiness, codebase details and style.
They identified the following changes, which are included in the candidate.

- A unit can change from A to B and back to A after prefill. Migration 229
  checks the reviewed stock and epoch under the purchase lock. Original
  committed requests remain replayable.
- An older order could receive into a later unit period. Migration 230 checks
  the epoch under the stock lock for new receipts. Linked receipt replay and
  cancellation remain available for reconciliation. Outstanding shipments
  already prevent unit changes, so their separate lifecycle is unchanged.
- Shared offers can refer to the same stock. Stock panels are keyed by store,
  offer and stock identity. The evidence panel also checks all three identities.
- The plan now lists affected files and verification cases. The evidence
  wording consistently describes consumption. Async state transitions and
  validation are formatted for review.

The SQL fixture covers prior-epoch rejection, original receipt replay and
cancellation. The concurrency fixture covers relabel against guarded purchase.
The Merchant browser journey covers switching shared offers and stale guarded
requests after a unit reversal.
