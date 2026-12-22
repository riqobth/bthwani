# Plan

Reuse the verified count in [231](../231-customer-order-qualification/spec.md),
the checkout review and the existing request guard. Commerce enforces the
cash confirmation in the order transaction and records it with the order.
The Customer app binds its confirmation to the account and reviewed details.
Preserve historical orders and wallet behavior.

Fleetbase Storefront at `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`,
`server/src/Models/Order.php` and `server/src/Support/OrderActivityFlow.php`,
provides lifecycle context. Its customer identity verification does not supply
this payment-backed decision. Shopify order risk indicators offer review
context. Retain the BTHWANI qualification authority and avoid importing code.

Verify SQL denial, evidence and replay, strict HTTP and saved-review parsing,
and actual Customer checkout including changed details and recovery.

## Consistency and review

- The UI and both checkout schemas carry the same optional confirmation.
- The saved review preserves confirmation and the server rechecks eligibility
  under the Customer lock before creating an order.
- Earlier SQL creation entry points are private to the checked path.
- The reviewed offers are required for confirmed cash and checked before commit.
- Qualified Customers bypass the routine prompt. Historical receipts remain
  replayable after qualification changes.
- The independent local review identified a legacy SQL bypass and inconsistent
  lock ordering. Both were corrected and covered by privilege and concurrency
  checks. Exceptional review and appeal remain outside this increment.
