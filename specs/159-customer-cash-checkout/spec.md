# Customer cash checkout

## Requirements
- FR-001 Show cash selection only for publicly visible stores with current synthetic cash terms and platform delivery.
- FR-002 Require explicit selection before sending cash checkout; preserve wallet and pickup behavior.
- FR-003 Revalidate terms at order creation and preserve the selected tender through recovery.
- FR-004 Show cash due and recorded custody without offering wallet payment for cash orders. Preserve older client representations.
- FR-005 Fail closed on unavailable eligibility and offer retry without losing cart or address.

## Acceptance
- AC-001 Verify eligibility, scope, effective dates and public data boundaries.
- AC-002 Verify selection, submission, readback and delivery request in the affected journey.
- AC-003 Verify compatibility and failure recovery without real provider activation.
