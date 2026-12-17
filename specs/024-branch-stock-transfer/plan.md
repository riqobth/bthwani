# Plan

Extend the existing Inventory owner, Stock and movement ledger. Keep central
offer and order references unchanged. Add branch-scoped rows only upon explicit
physical transfer, with exact receipt, additive Merchant API and current-scope
validation. Use existing app visual primitives, field validation and live
preview. No provider, dispatch, publication or storage-location inference.

A transfer pins Store access, then locks the existing unlocated Stock before
its branch balance. Central recount and checkout already serialize on that
Stock. This follows PostgreSQL's [consistent locking order guidance](https://www.postgresql.org/docs/current/explicit-locking.html#LOCKING-DEADLOCKS).

Keep the exact unresolved command in the Merchant workspace above its
focus-remounted screen, indexed by verified identity scope and Stock. Do
not write it to permanent storage or create another inventory ledger.
