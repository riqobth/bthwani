# Plan

Use the Finance ledger as the authority for available funds and a distinct
payout escrow account. Serialize reservations on the existing account row.
Capture the active Merchant identity and verified wallet version when the
request is accepted. Keep request, review and result evidence immutable.
Grant Finance payout review separately from wallet ownership review.

Use an authenticated synthetic provider adapter with idempotent dispatch and
lookup by original reference. Check the complete returned intent before
recording a result. Preserve the reservation while the provider outcome is
unknown. Execute provider requests outside database transactions.
Fence cancellation and submission using the same request lock. Preserve
unresolved commands independently across browser tabs and retain legacy keys.

Reuse the Merchant account workspace and Operator Finance workspace. Provide
request recovery and explicit review and reconciliation actions. Verify
permissions, concurrent reservations, replay, provider failure, restart,
wallet replacement and balanced postings.

Fleetbase Ledger at `c1c79e1ae4bd7d4a8cd2eaf3abfa144e70e8c31a` provides
payout and transaction attribution in `server/src/Services/WalletService.php`
and `server/src/Models/GatewayTransaction.php`. Its direct withdrawal
behavior does not establish BTHWANI's independent approval and reservation.
Retain BTHWANI's ledger and Finance authority without importing code.
