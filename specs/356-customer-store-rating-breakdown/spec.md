# Customer Store rating breakdown

## User outcome

A visitor can open a Store's rating summary and see its average, total and
distribution of scores without leaving the Store. Published written reviews
remain available from the same surface.

## Acceptance

- Show the count and average only from actual Store ratings. Display five
  score counts, including zero buckets, in descending order.
- The aggregate contains no Customer or order identifiers. Draft and withdrawn
  Stores remain unavailable. The counts and weighted total agree.
- Support opening and dismissing the dialog with touch and keyboard, accessible
  labels and readable light/dark and narrow/wide layouts.
- Distinguish no ratings from a failed read and offer retry. Public written
  reviews retain their existing moderation and paging behavior.

## Boundaries

The discovery domain owns the aggregate. Merchant and Operator do not write
ratings. Captain does not consume this public summary. Existing order rating
and review submission rules remain unchanged.
