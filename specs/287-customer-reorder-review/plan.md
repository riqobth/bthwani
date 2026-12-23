# Plan

Reuse the authorized order history, public catalogue and scoped cart draft book. Look up at most 50 historical offer IDs in one request. The public lookup and catalogue pagination share the same published, saleable projection. Missing offers remain unavailable. Merge selected quantities only when existing cart terms match current offers and the combined quantity fits available stock.

## Reference

Fleetbase revision 556f3ae88c36b7e457db10739d890f08590d82b9 was inspected at addon/services/storefront-order-actions.js and addon/components/storefront/order/actions.js. Its order action service supplies contextual actions and scoped order hydration. No matching reorder source was found in the tracked paths. BTHWANI retains its own authorized order reader, public catalogue and cart ownership. No AGPL code was imported.
