# Customer order action recovery

When a Customer pays for or cancels a Store order and the response is lost,
the order history must recover the outcome without creating a new payment
intent or cancelling a changed order. The Customer can review the exact order,
refresh its state and explicitly retry the original action when it remains
valid. The recovery remains visible if cancellation removes the order from the
active list, and survives a screen change or browser reload.

Use the existing authorized single-order reader and owning payment and order
operations. Scope local checkpoints to the signed-in account and environment.
Keep the payment request ID and cancellation revision from the original intent.
Never retry automatically or treat an unavailable or mismatched read as success.

## Acceptance

- A committed payment or cancellation is recognized from the exact authorized
  order after a lost response, including when the first readback is unavailable.
- An uncommitted payment can be explicitly retried with the original request ID.
  Cancellation retries use the original revision and stop when it changes.
- Read failures and changed amounts remain visible for review. A second intent
  cannot replace an unresolved action for the same order.
- Accounts and environments cannot read each other’s local checkpoints. No
  unauthorized order data is displayed.
- Exercise the Customer Web journey against the real API and verify the durable
  order and ledger outcomes. Record native verification separately.
