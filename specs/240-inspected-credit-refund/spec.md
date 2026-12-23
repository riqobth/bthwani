# Synthetic refund for an inspected item paid with internal credit

## Outcome

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns financial
effects; [Store Orders #52](https://github.com/riqobth/bthwani/issues/52)
owns return inspection. An authorized Finance operator can review the fully inspected
item of a settled single-line internal credit order and record its eligible synthetic
refund. The Customer and Merchant can read the resulting evidence within
their existing order access.

## Scope and authority

Owner decisions 44, 64 and 112 distinguish inspection, refund eligibility,
amount and settlement. Inspection or evidence attestation alone never moves
money. This increment covers only a fully returned single-line order with
proven original internal credit payment and settlement. Reverse the exact
original Merchant and platform shares. Partial quantities and multiple
lines require a separate allocation policy. Cash, mixed tender,
external providers, disputed allocations and historical records without exact
terms remain ineligible. No actual commercial or legal terms are approved.

Require an activated synthetic preview agreement captured at checkout,
an apparently intact full inspection and a current evidence attestation.
Only an active Operator with the separate synthetic refund grant can approve
the explicit full-return reason. The original Customer and Merchant cannot
approve their own benefit.

Bind the refund to the original order, full inspected quantity, original payment
and settlement, captured terms and the approved calculation. Show the exact
amount, currency, affected item and funding sources before confirmation.
Preserve immutable original evidence and create a linked balanced reversal.
Prevent duplicate or excessive refunds under concurrent requests. Never
recover a Merchant share from unavailable funds or change unrelated orders.

An uncertain result must be read by its original item and version before
retry. An exact replay returns the original receipt; changed evidence requires
a fresh review. Expose only role authorized readback and keep inspection and
refund state distinct.

## Acceptance

- Verify original payment and settlement evidence, quantity, currency,
  captured terms, arithmetic limits and eligible funding before posting.
- Deny missing, changed, conflicting or unauthorized evidence and repeated
  effects. Exercise concurrent refund attempts and insufficient funds.
- Preserve historical data and balanced postings, including exact original
  references and readback after restart.
- Exercise Operator confirmation and recovery and Customer and Merchant
  readback through real HTTP and browser journeys. Record evidence at #23
  and #52. Real provider and mixed/COD refunds remain separate work.
