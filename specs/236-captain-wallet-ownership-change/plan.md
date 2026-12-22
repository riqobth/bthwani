# Plan

Extend the Finance ownership registry and versioned request/review workflow
from [234](../234-wallet-ownership-change/spec.md) and
[235](../235-merchant-wallet-ownership-change/spec.md). Resolve the active
Captain from the authenticated subject and recheck admission under the same
Person-first lock ordering used by suspension. Preserve global provider-wallet,
request and proof uniqueness. Recheck proof expiry after contended inserts.

Reuse the provider adapter, reasoned Operator review and account-scoped Expo
recovery components. Add a Captain account entry independent of availability
and Store assignment. Keep role-specific routes and receipts distinct.

Fleetbase Ledger at `c1c79e1ae4bd7d4a8cd2eaf3abfa144e70e8c31a` models
wallets for multiple subjects and records provider references in
`server/src/Models/GatewayTransaction.php` and origin tracking in
`server/src/Services/InvoiceService.php`. The inspected responsibilities do
not establish BTHWANI's staff-approved replacement. Retain BTHWANI's Finance
and admission authorities without importing code.

Verify active and suspended Captains, role isolation, self-review denial,
proof expiry and contention, original-request recovery, version conflicts,
unchanged balances and historical binding ownership. Exercise the Captain and
Operator applications and HTTP contracts with synthetic fixtures.

Use a non-key update lock for Person serialization. This permits reviewer foreign
keys when two staff members review each other’s requests. Update the Customer
review function in v212 and use the same lock for Merchant writes.
