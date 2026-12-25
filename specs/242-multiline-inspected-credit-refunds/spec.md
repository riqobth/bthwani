# Inspected refunds across order lines

Finance (#23) records an authorized synthetic internal-credit refund for each
inspected line of a completed Store Order. Commerce (#52) owns inspection.
Customer and Merchant see only their own order receipts.

Use the original settled commission and line prices. For undiscounted orders
whose lines sum to the paid total, allocate commission by cumulative line value
in item ID order, rounding down at each boundary. Allocate returned units from
the start of the line. This retains every original minor unit across all lines,
regardless of refund order. Require exact unit prices. Discounts, fees, cash,
mixed tender and successive inspections of the same line remain outside scope.

Retain historical full and partial refunds and their request identities. Serialize
refunds on the order and enforce funding and cumulative limits. A retry returns
its original receipt, and conflicting requests cannot post again. Show the
selected quantity and source amounts before confirmation and recover by the
original request after an unknown result. No real terms or providers are activated.

Reference decision: adapt linked compensating entries from Fleetbase Ledger
`a2621691315e45a962f794b2939fea5ef6900d65`,
`server/src/Listeners/HandleProcessedRefund.php`. Retain BTHWANI's original
settlement, authorization and ledger. No reference code is imported.

Acceptance includes multiple lines in either order, rounding boundaries,
concurrent requests, funding failure, cross-path replay and role-scoped
readback. Verify real Operator, Customer and Merchant journeys and migrations.

## Alternatives and risks

Independent rounding per line can lose or duplicate the original commission.
Refunding the entire order cannot represent a single returned line. Cumulative
allocation preserves the original total and makes the result independent of
refund order.

Validate every line and its exact unit price before allocating. Serialize on the
order, fence request identities and lock funding accounts before posting.
Reject stale evidence and insufficient funds. Preserve historical receipt
keys and use a forward migration. The allocation scans the bounded order
lines once per candidate. Real provider refunds and repeated inspections of
the same line need separate policies.

## Per-line recovery in Customer and Merchant

Keep the item and inspected quantity visible during loading, absence and
failure. Identify each refresh action by item. A retry reads only that
role's receipt for that order and item. Other recorded lines remain visible.
Require matching currency, identity and quantities and a refund no larger
than the original line. Preserve full-line coupon discounts. No new posting
authority, allocation policy or external transfer is introduced.
