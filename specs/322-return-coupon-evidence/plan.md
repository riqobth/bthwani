# Plan

## Ownership and reference

Promotions owns the immutable redemption, Commerce owns order lines, and
Finance owns the return evidence and attestation. Reuse the existing
[refund owner](../320-merchant-coupon-full-refund/spec.md) and the
[inspected refund plan](../240-inspected-credit-refund/plan.md). Its Fleetbase
Ledger comparison at `a2621691315e45a962f794b2939fea5ef6900d65` covers
`server/src/Listeners/HandleProcessedRefund.php` and
`server/src/Services/InvoiceService.php`. Adapt the linked reversal approach
without importing AGPL source. The existing BTHWANI capture and journal
contracts supply the required evidence.

## Steps

1. Extend the Finance snapshot for captured coupons and keep the original
   snapshot unchanged for orders without one.
2. Add a negotiated read projection and require explicit coupon review in the
   existing attestation owner. Retain the old write signature for non-coupon
   orders only.
3. Validate exact captured amounts and lines in the shared client. Display
   them in the Operator workspace and prevent unsupported refund routing.
4. Reject coupon orders in the partial-refund owner. Verify migration, historical
   replay, corruption, permission, client and browser behavior.
