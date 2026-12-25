# Plan

1. Reuse the Inventory purchase, stock receipt, lot and cancellation owners.
   Introduce typed entry points that validate the immutable stock kind; route
   the legacy reviewed writer and the typed writer through the same core.
2. Serialize receipt and cancellation on the existing purchase row. Reuse
   the existing stock and branch writers only after typed validation, and
   preserve the shared receipt identity and lot evidence.
3. Add scoped HTTP and typed client contracts. Extend the Merchant measured
   stock journey with supplier selection, review, partial receipt, rejection,
   cancellation and the existing durable command recovery mechanism.
4. Qualify runtime-role SQL, concurrent writers, HTTP, client validation and
   the Merchant browser journey. Record exact evidence and native limits.

The initial scope uses physical base units and existing stock limits. It
does not introduce purchase prices, external payment or a second inventory
ledger. Reuse #326's typed stock identity and #24's purchase authority.
