# Plan

Commerce owns the Customer's completed orders and reads Finance-owned payment
evidence through the existing domain boundary. The authenticated account
shows progress without enforcing a checkout decision. Keep uncertain results
explicit and avoid introducing a separate trust score or write path.

Fleetbase Storefront at 1b6c0b07a850e8253ec6609632b9af8165a0c3f5 provides
server/src/Models/Order.php and server/src/Support/OrderActivityFlow.php for
order lifecycle, and server/src/Http/Controllers/v1/CustomerController.php
for verification. The inspected flows do not establish the approved
three-order payment-backed qualification. Reuse BTHWANI's canonical order and
finance evidence. Fleetbase verification codes establish identity, a different
responsibility. [Shopify's order risk analysis](https://help.shopify.com/en/manual/fulfillment/managing-orders/protecting-orders/fraud-analysis)
provides order-specific indicators for review. It does not replace the
approved threshold or local payment evidence.

Verify ownership, duplicate avoidance, missing and conflicting evidence,
refunds and cash, and account rendering against the real HTTP contract.
