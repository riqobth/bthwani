# Plan

Extend the existing Store order transition with a revision-bound replacement
command. Inventory owns lot selection and audit. Commerce locks and authorizes
the order, checks delivery custody and advances the revision. Guard preparation,
pickup and direct completion at the owning transitions. Keep existing release
and consumption behavior after custody. Expose confirmation from the existing
Merchant stock review. Verify SQL, HTTP, browser, retries and concurrent stock.
