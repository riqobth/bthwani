# Verification

The full migration verifier passed 348 checks through v170. The SQL fixture covers expired availability, reservation and release, direct transfers, partial shipments, scoped adjustment replay, and count guards. Local source checks and HTTP contract validation passed. The client suite passed 315 tests. The focused Merchant browser journey passed 42 checks, including lost-response recovery for a lot adjustment.

Only new receipts with a lot code establish tracked balances. Earlier and unlabelled stock remains unallocated. Expiry is checked at new reservation time. Previously held orders require operational review if delivery is delayed past expiry.
