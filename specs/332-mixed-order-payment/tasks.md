# Tasks

- [x] T001 Inspect existing payment owners and Fleetbase references.
- [x] T002 Review split, lock order, lifecycle and refund boundaries.
- [x] T003 Implement immutable checkout and Finance source evidence.
- [x] T004 Complete hold, cancellation, coverage, collection and settlement.
- [ ] T005 Complete eligible refunds and scoped readback (mixed orders currently fail closed with `409` in SQL and `InspectedWalletRefundPanel.tsx` so cash is never credited as wallet funds; cash-return evidence/policy still required before enabling mixed refunds).
- [x] T006 Integrate contracts and affected role journeys.
- [x] T007a Verify PostgreSQL concurrency and the four Web journeys.
- [x] T007b Full historical migration qualification passed (`python3 -B tools/locked-migrate/verify.py`: `668 checks passed`; native device acceptance is no longer required for issue closure under `docs/DEVELOPMENT.md`).
- [x] T008 Record evidence and remaining work in #23 and #52.
- [x] T009 Use the same Arabic split state in Customer details and exported summaries. Check all five labels and the downloaded Web receipt before the wallet hold.
