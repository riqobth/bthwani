# Verification

The full migration verifier passed 348 checks through v170. The SQL fixture covers expired availability, reservation and release, direct transfers, partial shipments, scoped adjustment replay, and count guards. Local source checks and HTTP contract validation passed. The client suite passed 315 tests. The focused Merchant browser journey passed 42 checks, including lost-response recovery for a lot adjustment.

Only new receipts with a lot code establish tracked balances. Earlier and unlabelled stock remains unallocated. Expiry is checked at new reservation time. Previously held orders require operational review if delivery is delayed past expiry.

## Held lot expiry review

Migration 184 reads only held allocations for an authorized Store owner and reports expired recorded lots by lot ID, code, unit, quantity and expiry. Pages contain up to 100 lots and use the last ID as a cursor. The read does not change reservations or order status. Untracked stock cannot be assessed for expiry.

The current-schema PostgreSQL fixture passed with expiry during a hold, release, foreign access and 101-lot pagination. The Merchant Chrome journey passed with a real owner read and injected expiry, read failure and pagination recovery. The HTTP qualification also checks customer and anonymous denial. Source checks and the Merchant Web build passed.

The full historical migration verifier has not been rerun after adding migration 184. Independent fresh-context design review is unavailable in this session. The local review covers ownership, read-only behavior, cursor ordering and failure recovery.
