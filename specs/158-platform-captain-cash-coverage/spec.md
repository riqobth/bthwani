# Platform Captain cash coverage
## Requirements
- FR-001 Reserve eligible balance atomically at assignment for explicitly selected synthetic cash orders.
- FR-002 Preserve wallet orders and historical receipts; release only before custody on decline or reoffer.
- FR-003 Record collection once against the original reservation and allocate under captured terms.
- FR-004 Reject unauthorized, conflicting and insufficient coverage; recover original outcomes.
## Acceptance
AC-001 Concurrent claims cannot exceed available coverage.
AC-002 Collection and settlement balance, replay and readback remain correct.
AC-003 No real provider or commercial activation.

## Limits
This slice implements reservation and collection against existing confirmed balances.
Official wallet verification, provider top-up and payout integration remain unimplemented.
Cash selection is available through the API for eligible synthetic terms only.
