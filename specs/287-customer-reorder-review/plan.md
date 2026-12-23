# Plan
Reuse the authorized order history, public catalog paging and scoped cart draft book. Read catalog pages until the historical items are found or the catalog ends. Bound each loading batch and offer continuation. Merge selected quantities only when existing cart terms match current offers. Verify changes, missing items and concurrent cart edits.

## Reference
Fleetbase revision 556f3ae88c36b7e457db10739d890f08590d82b9 was inspected at addon/services/storefront-order-actions.js and addon/components/storefront/order/actions.js. Its order action service supplies contextual actions and scoped order hydration. No matching reorder source was found in the tracked paths. BTHWANI retains its own authorized order reader, public catalog and cart ownership. No AGPL code was imported.
