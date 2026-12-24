# Verification tasks

- [x] Verify role isolation, monotonic read positions and concurrent arrival.
- [x] Verify bounded inbox paging, revocation and migration privileges.
- [x] Exercise both roles and read acknowledgement in Chrome.

The locked migration verifier passed 174 checks. The focused Chrome/API
journey passed 38 checks, including read positions, role isolation, inbox
paging, revocation and acknowledgement in both applications.

Checked tasks refer to the historical verification recorded above. Recheck affected behavior when source or acceptance changes.
- [x] Verify conversation visibility and draft recovery after returning to the application.
- [x] Verify Customer and Merchant notification histories clear on denial and recover on retry.

The shared notification lifecycle is qualified with the support journey in
`specs/061-support-notification-history/tasks.md`.
