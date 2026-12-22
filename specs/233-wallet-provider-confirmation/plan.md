# Plan

Finance owns the synthetic customer wallet binding, transfer evidence and
journal posting. The application accepts only a provider and original
reference. An authenticated loopback adapter reads the provider's evidence.
Provider A supplies a flat transfer and Provider B supplies a transaction
with nested amounts and different state names. Both map to the same Finance
contract after strict validation.

Serialize by provider and reference, lock the person and affected accounts,
then write a balanced journal once. Credit the gross amount to the Customer,
record the provider fee as a platform expense and reconcile net clearing.
Check resulting balances against the supported integer range before posting.
Preserve terminal receipts for authorized recovery even when the provider is
unavailable. Pending transfers require a fresh provider read.

The local synthetic binding explicitly identifies a Customer wallet. Merchant
and Captain wallets, ownership changes, real provider activation and payout
approval remain separate work. Runtime access to direct legacy credit is
revoked. Historical entries remain intact.

## Reference and review

Fleetbase Ledger at `c1c79e1ae4bd7d4a8cd2eaf3abfa144e70e8c31a`
records gateway interactions with unique references in
`server/src/Models/GatewayTransaction.php` and payment origin in
`server/src/Services/InvoiceService.php`. Adopt the reference identity
principle and retain BTHWANI's ledger and authorization. No external code is
imported. Provider protocol and commercial activation require owner decisions.

Fresh local review identified provider restart recovery, cumulative numeric
bounds and role-specific wallet ownership. Terminal Finance readback, locked
balance checks and explicit Customer bindings address the scoped findings.
The two synthetic protocols remain isolated from real providers.
