# Plan

## Ownership and contracts

Commerce owns the order revision and captured terms. Finance owns the payment
attempt and posts under the existing order and account locks. Extend
`POST /orders/{id}/pay` with the optional `terms` object defined in the spec.
Add a scoped `GET /orders/{id}/payment-attempts/{requestId}` read contract.
Keep the successful pay response as the existing ledger entry summary.

## Reference decision

Reuse [318](../318-customer-order-action-recovery/analysis.md) for the
Customer checkpoint and its documented payment race. Reuse
[307](../307-payment-hold-replay/analysis.md) for the order-lock and
released-hold behavior. Its Fleetbase Storefront comparison identifies
revision `1b6c0b07a850e8253ec6609632b9af8165a0c3f5` and
`server/src/Support/OrderPayments.php`. Preserve BTHWANI's ledger and
authorization. No external code is imported.

## Steps

1. Add the Finance-owned immutable attempt record and a fenced write. Check
   current Customer ownership and serialize the request ID and order. Compare
   reviewed terms before a new hold and write the attempt with the hold in the
   same transaction. Check recorded input before replay.
2. Restrict the legacy write path to existing active holds. Preserve original
   hold, release and settlement evidence. Keep account lock ordering and
   balance checks from [271](../../backend/database/migrations/00271_active_payment_hold_replay.sql).
3. Publish the additive OpenAPI contract and scoped attempt read. Regenerate
   SQL and API bindings. Validate complete requests and exact responses.
4. Update the Customer checkpoint and recovery to use the original terms and
   request identity. Show changed terms, unavailable reads and terminal
   outcomes explicitly. Preserve account and environment isolation.
5. Verify upgrade, race, permission, replay and browser recovery cases before
   recording acceptance at #52 and #23.
