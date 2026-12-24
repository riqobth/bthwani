# Captured coupon evidence for inspected returns

Owners [#23](https://github.com/riqobth/bthwani/issues/23) and
[#52](https://github.com/riqobth/bthwani/issues/52).

## Outcome

An Operator can read and explicitly review an inspected order with a captured
Merchant-funded coupon. The order's gross lines, captured discount and net
payment reconcile. The existing full-refund journey remains available for a
fully returned single line. Coupon refunds across lines or partial quantities
remain unavailable until an allocation rule is approved.

## Acceptance

- Preserve the legacy response and the no-coupon attestation hash. Return
  captured coupon evidence only through the negotiated projection.
- Validate Store, coupon identity, currency, funding, release state, exact line
  arithmetic, subtotal, discount calculation and net total.
- Bind coupon attestations to the captured terms and all order lines. Require
  explicit coupon review at the write owner. Old clients cannot attest a
  coupon, including one that rounds to zero.
- Show the captured coupon and complete line evidence before confirmation.
  Deny stale reviews and partial coupon refunds. Preserve recorded receipts.
- Verify SQL, HTTP, typed client and Operator browser behavior, including
  malformed evidence and upgrade recovery.
