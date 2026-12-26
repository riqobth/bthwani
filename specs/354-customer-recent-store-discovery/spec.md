# Recently published Stores

Customers can order marketplace Store results by the time of the current
publication. The ordering works with existing search and filters.

## Acceptance

- Return the actual publication time for published Stores, including direct
  Store reads. Never expose draft or withdrawn Store information.
- Show an “الأحدث نشرًا” ordering option. Sort descending by publication time,
  with a stable ID tie-breaker. Unknown times sort last.
- Retain the current default, name and availability ordering. Changing the
  order resets pagination and preserves search and filters.
- A republished Store uses its current publication time. Unpublished Stores
  remain absent. Verify the SQL, HTTP contract and Customer Web journey.
