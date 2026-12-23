# Tasks

- [x] T1 Establish shared payout storage and lifecycle with Merchant compatibility.
- [x] T2 Reserve only eligible Captain earnings against the approved wallet and COD holds.
- [x] T3 Preserve combined balance capacity, immutable evidence and cancellation fences.
- [x] T4 Integrate Finance review and synthetic provider reconciliation for Captains.
- [x] T5 Publish contracts and integrate Captain and Operator journeys.
- [x] T6 Verify permissions, races, unknown outcomes, restart, capacity and ledger balance.
- [x] T7 Qualify HTTP and browser journeys and record acceptance evidence at #23.

## Evidence

- Locked migration qualification: 458 checks passed in 313 seconds, including concurrent COD and payout reservations, cancellation and interruption recovery.
- Browser and HTTP qualification: 57 checks passed in 44.146 seconds; Postman 12 cases and 48 assertions, zero failures. Merchant regression: 32 checks passed.
- Live and fast checks passed. The bounded 100x input and receipt check caught three targeted mutations. Synthetic provider only. Browser payout recovery requires HTTPS and Web Locks.
