# Plan

## Ownership

Extend the existing Finance full-refund candidate and command in a forward
migration. Promotions remains the owner of captured redemptions. Commerce
owns the order and inspection. Keep the existing API, response shape and
clients. The existing Operator panel displays the exact net and shares.

## Reference decision

The existing BTHWANI refund owner already proves and reverses the original
ledger entries. Fleetbase Ledger at
`a2621691315e45a962f794b2939fea5ef6900d65` links processed refunds to
reversal journals in `server/src/Listeners/HandleProcessedRefund.php` and
requires refunds for paid invoices in `server/src/Services/InvoiceService.php`.
The [240 plan](../240-inspected-credit-refund/plan.md) records the comparison.
Adapt linked reversal within BTHWANI. No AGPL source is imported.

## Steps

1. Validate the captured coupon against the original single line and net
   order. Include its complete snapshot and exact line in the evidence hash.
2. Keep original payment, settlement and posting checks and the existing
   request and account locks. Lock the coupon under the order lock while
   posting. Recheck funds after account locks.
3. Verify migration and unchanged historical receipts with isolated SQL,
   competing sessions and the existing HTTP and browser journey.
4. Record measured evidence and remaining exclusions with #23 and #52.
