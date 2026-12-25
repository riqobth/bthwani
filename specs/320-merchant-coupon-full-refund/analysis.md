# Consistency and risk analysis

## Alternatives

The old full-refund candidate compares the gross line with the net order,
which rejects valid discounted purchases. Refunding the gross line would
create credit beyond the original payment. Allocating the discount across
multiple lines or partial quantities would require a separate approved
allocation rule. This increment uses the exact original net for a fully
returned single line and retains the existing rejection for other cases.

The captured redemption is authoritative after checkout. The coupon ID is
checked against its immutable Store and code identity, while current
eligibility and pricing are irrelevant. The evidence version includes the
captured coupon row and exact line, including when percentage rounding
produces a zero discount. Orders without a captured coupon retain the
original hash input. An unrecorded zero-coupon approval requires a fresh
review after upgrade. Existing receipts remain immutable and exact replay
returns the original receipt.

## Transaction and recovery

The Finance approver check share-locks the current local identity, Operator
and separate grant. The command serializes the request identity, locks the
order and share-locks the captured redemption and Store ownership mapping.
The settlement beneficiary must match that Store's Merchant. The command
fences the partial-refund path, locks accounts in ID order and rechecks
balances after waiting. Store ownership is created once in the current
product. A future transfer needs captured ownership evidence or an explicit
transfer policy before refunds can cross that boundary.
Payouts use the same account locks. A competing payout can make the refund
ineligible without producing a posting. External identity-provider session
revocation after HTTP authentication cannot be atomically locked locally.

Each successful command creates one balanced linked reversal using the
original hold, settlement and Merchant beneficiary. A lost response is
resolved by scoped readback and exact request replay. The coupon redemption
remains consumed. No external transfer or actual commercial decision is
implied.

The migration replaces the existing owner functions without rewriting
orders, receipts or journals. Rolling back code can remove access to the
new behavior. Recover by rolling forward with the compatible binary and
migration. The migration deliberately does not restore a weaker writer.
