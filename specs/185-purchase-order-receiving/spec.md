# Purchase order receiving

## User scenario

A Merchant orders a quantity of one Store offer from a named supplier and records deliveries as they arrive. Each receipt updates the existing Inventory balance and leaves the remaining ordered quantity visible.

## Requirements

- Create a single-offer purchase order with an explicit supplier, quantity and unit snapshot.
- Restrict reads and writes to the current Store owner with an active access grant.
- Support partial receipts at the central location or an enabled branch through the existing stock receiving authority.
- Reject over-receipt, changed request identities and duplicate delivery references. Replay an unchanged request without duplicating stock.
- Preserve pending commands across app reload and require explicit confirmation before submission.
- Page older purchase orders using a Store-scoped cursor.

## Acceptance

- PostgreSQL verifies authorization, partial receipt, replay, over-receipt and runtime privilege boundaries.
- HTTP and browser journeys verify concurrent receipts and recovery after a lost response.
- Supplier directory, multi-line purchase orders, cancellation, supplier invoices, lot and expiry tracking remain separate work.
