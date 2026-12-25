# Marketplace basket review

## Outcome

A Customer comparing a Store basket can see which participating Stores have
matching offers, which lines cannot be matched, and whether a total is complete.
The comparison is read-only. Checkout remains a separate reviewed commitment.

## Acceptance

- Use only published, consenting Stores and their public saleable offers.
- Match only unambiguous GTIN identities and equal sale units and currencies.
- Show missing, ambiguous, unidentified, incompatible and insufficient lines.
- Show a full merchandise total only when every requested line is matched.
  Label partial subtotals and exclude unknown delivery costs and discounts.
- Bound results with a cursor, preserve the original basket, and reject stale
  source terms. No reservation, payment or order is created.
- Preserve the existing complete-only HTTP contract for older consumers.
  Verify permission changes, duplicate identities, stock, arithmetic and UI.
