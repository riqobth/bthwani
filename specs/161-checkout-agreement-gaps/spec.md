# Checkout agreement gaps

## Requirements
- FR-001 A Store with scheduled terms and no currently effective version cannot start checkout in that currency.
- FR-002 A Store without a schedule retains the existing wallet behavior.
- FR-003 Recheck eligibility for free pickup as well as paid checkout, and retain the cart on failure.

## Acceptance
- AC-001 Verify future, expired, active and unscheduled terms against order creation.
- AC-002 Verify the public response reveals no agreement details and the Customer can retry.
