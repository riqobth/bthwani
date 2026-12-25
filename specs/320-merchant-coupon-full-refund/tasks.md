# Tasks

- [x] T1 Confirm the approved full-refund boundary and reference decision.
- [x] T2 Implement captured coupon validation and evidence binding.
- [x] T3 Verify SQL arithmetic, scope, original postings, replay and
  competing payout and revocation in isolated PostgreSQL.
- [x] T4 Verify the real HTTP and three-role browser journey.
- [x] T5 Record measured verification and remaining acceptance.

## Verification

`python3 -B tools/locked-migrate/verify-merchant-coupon-refund.py`
passed in 34.00 seconds. The runner upgrades historical no-coupon and
rounded-zero coupon refunds from v281, compares recorded evidence and checks
exact replay. An unrecorded rounded-zero approval requires fresh review.
The runner exercises coupon arithmetic, expiry and deactivation, permissions,
unsupported returns, concurrent replay, revocation, Store ownership and a
competing synthetic payout against disposable PostgreSQL.

Staged sqlc generation produced the same 51 bindings in 8.44 seconds.
The bounded 100x property caught 8 of 8 deliberately seeded SQL defects.
The mutation list is `tools/locked-migrate/merchant_coupon_refund_mutations.json`
and the results are in `verify/mutation/merchant-coupon-full-refund.txt`.

The focused coupon refund journey passed 32 checks with real HTTP,
PostgreSQL and the Operator, Customer and Merchant Web applications in
40.83 seconds. The expanded Postman collection subsequently passed 11
requests and 44 assertions. Its combined rerun reached the browser with a
stale Customer export while independent payment work was in progress.
The browser result above predates that unrelated source change.
