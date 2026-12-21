# Tasks

- [x] Add scoped Inventory read and migration verification.
- [x] Integrate HTTP, client and Merchant shipment review.
- [x] Verify expiry, partial resolution, scope and browser recovery.

## Evidence

The full isolated migration verifier passed 388 checks through v189.
The SQL fixture covers expiry after dispatch, partial arrival, loss, foreign
access and pagination. The focused HTTP journey passed 43 checks, including
owner, foreign and anonymous access. Chrome verified shipment recovery and
the expiry review failure and retry display using a simulated expired lot.

The browser's expired-lot response was simulated. PostgreSQL verified the
actual expired lot data independently. The review has no effect on shipment
resolution or financial state. Untracked quantities cannot be assessed.
Native device acceptance and independent fresh-context review remain unverified.
