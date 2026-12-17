# Plan

Extend the existing Inventory owner, Stock and movement ledger. Keep central
offer and order references unchanged. Add branch-scoped rows only upon explicit
physical transfer, with exact receipt, additive Merchant API and current-scope
validation. Use existing app visual primitives, field validation and live
preview. No provider, dispatch, publication or storage-location inference.

A transfer pins Store access, then locks the existing unlocated Stock before
its branch balance. Central recount and checkout already serialize on that
Stock. This follows PostgreSQL's [consistent locking order guidance](https://www.postgresql.org/docs/current/explicit-locking.html#LOCKING-DEADLOCKS).

Keep the exact unresolved command indexed by verified identity scope and Stock. On Web,
write only the validated command and numeric Store/Offer IDs to tab-local
session storage before sending; never store credentials. If the tab cannot
save the record, do not send the new command. Clear only the matching
request after a definitive result. Native uses the installed SecureStore
adapter, restricted to the current device and separated by API/identity
origin pair. Do not create another inventory ledger.
